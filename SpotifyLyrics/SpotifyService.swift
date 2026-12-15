import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

// MARK: - Models

struct NowPlaying: Equatable, Sendable {
    let trackID: String
    let title: String
    let artist: String
    let album: String
    let durationMs: Int
    let progressMs: Int
    let isPlaying: Bool
    /// When this sample was received, used to interpolate progress locally.
    let sampledAt: Date
}

enum SpotifyError: LocalizedError {
    case notLoggedIn
    case missingClientID
    case http(Int, String)
    case authCancelled
    case badResponse

    var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "尚未登入 Spotify"
        case .missingClientID: return "請先輸入 Spotify Client ID"
        case .http(let code, let body): return "Spotify 回應 \(code)：\(body)"
        case .authCancelled: return "已取消登入"
        case .badResponse: return "Spotify 回應格式異常"
        }
    }
}

// MARK: - Keychain (refresh token only; never the client secret — PKCE needs none)

enum KeychainStore {
    private static let service = "com.github.chouyangchien.spotifylyrics"

    static func save(_ value: String, key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load(key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Spotify Web API + Authorization Code with PKCE

@MainActor
final class SpotifyService: NSObject, ObservableObject {
    static let redirectURI = "spotifylyrics://callback"
    private static let scopes = "user-read-currently-playing user-read-playback-state"
    private static let refreshTokenKey = "spotify.refreshToken"

    @Published private(set) var isLoggedIn: Bool

    private var accessToken: String?
    private var accessTokenExpiry: Date = .distantPast
    private var authSession: ASWebAuthenticationSession?

    var clientID: String {
        get { UserDefaults.standard.string(forKey: "spotify.clientID") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "spotify.clientID") }
    }

    override init() {
        isLoggedIn = KeychainStore.load(key: Self.refreshTokenKey) != nil
        super.init()
    }

    // MARK: Login / logout

    func login() async throws {
        guard !clientID.isEmpty else { throw SpotifyError.missingClientID }
        let verifier = Self.randomURLSafeString(length: 64)
        let challenge = Self.codeChallenge(for: verifier)

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: Self.scopes),
        ]
        guard let url = components.url else { throw SpotifyError.badResponse }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "spotifylyrics") { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if let error = error as? ASWebAuthenticationSessionError,
                          error.code == .canceledLogin {
                    continuation.resume(throwing: SpotifyError.authCancelled)
                } else {
                    continuation.resume(throwing: error ?? SpotifyError.badResponse)
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            session.start()
        }

        guard let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "code" })?.value
        else { throw SpotifyError.badResponse }

        try await exchangeToken(form: [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ])
        isLoggedIn = true
    }

    func logout() {
        accessToken = nil
        KeychainStore.delete(key: Self.refreshTokenKey)
        isLoggedIn = false
    }

    // MARK: Currently playing

    /// Returns nil when nothing is playing (HTTP 204) or the item is not a track.
    func currentlyPlaying() async throws -> NowPlaying? {
        let token = try await validAccessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/currently-playing")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.badResponse }

        switch http.statusCode {
        case 204:
            return nil
        case 401:
            accessToken = nil
            accessTokenExpiry = .distantPast
            throw SpotifyError.http(401, "token 已失效，將自動重新取得")
        case 200:
            break
        default:
            throw SpotifyError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(CurrentlyPlayingResponse.self, from: data)
        guard let item = decoded.item, item.type == "track" else { return nil }
        return NowPlaying(
            trackID: item.id,
            title: item.name,
            artist: item.artists.map(\.name).joined(separator: ", "),
            album: item.album.name,
            durationMs: item.durationMs,
            progressMs: decoded.progressMs ?? 0,
            isPlaying: decoded.isPlaying,
            sampledAt: Date()
        )
    }

    // MARK: Token handling

    private func validAccessToken() async throws -> String {
        if let accessToken, Date() < accessTokenExpiry.addingTimeInterval(-30) {
            return accessToken
        }
        guard let refreshToken = KeychainStore.load(key: Self.refreshTokenKey) else {
            throw SpotifyError.notLoggedIn
        }
        guard !clientID.isEmpty else { throw SpotifyError.missingClientID }
        try await exchangeToken(form: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ])
        guard let accessToken else { throw SpotifyError.badResponse }
        return accessToken
    }

    private func exchangeToken(form: [String: String]) async throws {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form
            .map { "\($0.key)=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.badResponse }
        guard http.statusCode == 200 else {
            throw SpotifyError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        accessToken = token.accessToken
        accessTokenExpiry = Date().addingTimeInterval(TimeInterval(token.expiresIn))
        if let refreshToken = token.refreshToken {
            KeychainStore.save(refreshToken, key: Self.refreshTokenKey)
        }
    }

    // MARK: PKCE helpers

    private static func randomURLSafeString(length: Int) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars.randomElement(using: &generator)! })
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    // MARK: Wire types

    private struct TokenResponse: Decodable {
        let accessToken: String
        let expiresIn: Int
        let refreshToken: String?
        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiresIn = "expires_in"
            case refreshToken = "refresh_token"
        }
    }

    private struct CurrentlyPlayingResponse: Decodable {
        let isPlaying: Bool
        let progressMs: Int?
        let item: Item?
        enum CodingKeys: String, CodingKey {
            case isPlaying = "is_playing"
            case progressMs = "progress_ms"
            case item
        }
        struct Item: Decodable {
            let id: String
            let name: String
            let type: String
            let durationMs: Int
            let artists: [Artist]
            let album: Album
            enum CodingKeys: String, CodingKey {
                case id, name, type, artists, album
                case durationMs = "duration_ms"
            }
        }
        struct Artist: Decodable { let name: String }
        struct Album: Decodable { let name: String }
    }
}

extension SpotifyService: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
