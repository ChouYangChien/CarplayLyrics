import AuthenticationServices
import CryptoKit
import Foundation
import SpotifyiOS
import UIKit

/// Talks directly to the Spotify app on this device through Spotify's
/// official iOS SDK (App Remote). Player state (track + playback
/// position) comes over local IPC, not the Web API, so it may work
/// without Premium: Premium is only required to play a chosen track
/// on demand.
///
/// Authorization has two paths:
/// - Built-in App Remote authorization (`authorizeAndPlayURI`) only
///   yields a short-lived access token (~1 hour) with no way to renew
///   it, so a Shortcuts automation running locked in the background
///   the next day always finds an expired token and gets stuck.
/// - Authorization Code with PKCE (Spotify's recommended flow for
///   mobile apps, no client secret, no backend) additionally yields
///   a refresh token. With it stored, the app can silently mint a
///   fresh access token in the background — no unlock, no app
///   switch — which is what makes the CarPlay-connect automation
///   usable for someone who swipes the app away after each drive.
///
/// Interactive authorization (web sheet or Spotify app switch) only
/// ever runs from an explicit tap in the foreground. Background
/// connects use the stored token / silent refresh and otherwise
/// wait and retry, because App Remote also needs Spotify awake
/// (playing) before it accepts a connection.
final class SpotifyRemoteService: NSObject, SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate, ASWebAuthenticationPresentationContextProviding {
    var onTrack: ((NowPlaying) -> Void)?
    var onStatus: ((String) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?
    var onBackgroundAuthChange: ((Bool) -> Void)?

    private(set) var isConnected = false
    private var appRemote: SPTAppRemote?
    private var triedSavedToken = false
    private var savedTokenFailures = 0
    private var isConnecting = false
    private var lastConnectAttempt: Date?
    private var isRefreshingToken = false
    private var authSession: ASWebAuthenticationSession?
    private var pendingCodeVerifier: String?

    static let redirectURI = "carplaylyrics://callback"

    var clientID: String {
        get { UserDefaults.standard.string(forKey: "spotifyClientID") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "spotifyClientID") }
    }

    /// True once PKCE authorization has stored a refresh token, so
    /// background connects can renew the access token silently.
    var hasBackgroundAuth: Bool {
        !(UserDefaults.standard.string(forKey: "spotifyRefreshToken") ?? "").isEmpty
    }

    private var storedAccessToken: String? {
        let token = UserDefaults.standard.string(forKey: "spotifyRemoteToken") ?? ""
        return token.isEmpty ? nil : token
    }

    /// Whether the stored access token is known to still be valid.
    /// Tokens from the old built-in flow have no recorded expiry;
    /// those are tried once and cleared if Spotify rejects them.
    private var storedTokenUsable: Bool {
        guard storedAccessToken != nil else { return false }
        let expiry = UserDefaults.standard.double(forKey: "spotifyTokenExpiry")
        return expiry == 0 || Date().timeIntervalSince1970 < expiry - 60
    }

    /// Connects to the Spotify app. With `interactive: false` (the
    /// default, used by auto-connect, polling, reconnects and the
    /// Shortcuts action) this never opens another app: it uses the
    /// stored token, silently refreshes it when expired, or waits.
    /// Only an explicit tap passes `interactive: true`, which may
    /// run the one-time PKCE authorization sheet.
    func connect(clientID: String, interactive: Bool = false) {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onStatus?("請先填入 Spotify Client ID")
            return
        }
        guard !isConnected, !isRefreshingToken else { return }
        // Polling calls this every second while disconnected; do not
        // hammer Spotify (or recreate the remote) on every tick.
        // A stuck attempt (Spotify asleep, no callback) times out
        // after 10 s so the next poll can retry once playback starts.
        if let last = lastConnectAttempt {
            let elapsed = Date().timeIntervalSince(last)
            if elapsed < 5 || (isConnecting && elapsed < 10) { return }
        }
        guard let redirectURL = URL(string: Self.redirectURI) else { return }
        let remote: SPTAppRemote
        if let existing = appRemote {
            remote = existing
        } else {
            let configuration = SPTConfiguration(clientID: trimmed, redirectURL: redirectURL)
            configuration.playURI = ""
            remote = SPTAppRemote(configuration: configuration, logLevel: .error)
            remote.delegate = self
            appRemote = remote
        }

        if interactive {
            authorize(remote)
        } else if storedTokenUsable, let token = storedAccessToken {
            triedSavedToken = true
            isConnecting = true
            lastConnectAttempt = Date()
            remote.connectionParameters.accessToken = token
            onStatus?("正在連接 Spotify App…")
            remote.connect()
        } else if interactive {
            authorize(remote)
        } else if hasBackgroundAuth {
            refreshAccessToken(clientID: trimmed) { [weak self] success in
                guard let self else { return }
                if success {
                    self.lastConnectAttempt = nil
                    self.connect(clientID: trimmed, interactive: interactive)
                } else if interactive {
                    self.startPKCEAuthorization(clientID: trimmed)
                } else {
                    self.onStatus?("Spotify 授權續期失敗，等待重試…")
                }
            }
        } else {
            onStatus?("尚未啟用背景自動連接，請開啟 App 按「啟用背景自動連接」一次")
        }
    }

    /// One-time interactive authorization that stores a refresh
    /// token for silent background renewal. Falls back to the
    /// built-in App Remote authorization if the token exchange
    /// fails, so connecting still works the old way.
    func enableBackgroundAuth(clientID: String) {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onStatus?("請先填入 Spotify Client ID")
            return
        }
        startPKCEAuthorization(clientID: trimmed)
    }

    private func authorize(_ remote: SPTAppRemote) {
        onStatus?("正在開啟 Spotify 授權…")
        remote.authorizeAndPlayURI("") { [weak self] success in
            if !success {
                self?.onStatus?("無法開啟 Spotify App，請確認已安裝並登入")
            }
        }
    }

    // MARK: PKCE authorization

    private func startPKCEAuthorization(clientID: String) {
        let verifier = Self.makeCodeVerifier()
        pendingCodeVerifier = verifier
        var components = URLComponents()
        components.scheme = "https"
        components.host = "accounts.spotify.com"
        components.path = "/authorize"
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "scope", value: "app-remote-control"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: Self.codeChallenge(for: verifier)),
        ]
        guard let url = components.url else { return }
        onStatus?("正在開啟 Spotify 授權…")
        let session = ASWebAuthenticationSession(
            url: url,
            callback: .customScheme("carplaylyrics")
        ) { [weak self] callbackURL, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.authSession = nil
                if let callbackURL,
                   let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                       .queryItems?.first(where: { $0.name == "code" })?.value {
                    self.exchangeCode(code, clientID: clientID)
                } else if error != nil {
                    // User cancelled the sheet; do not bounce them
                    // into the Spotify app uninvited.
                    self.onStatus?("已取消 Spotify 授權")
                } else {
                    self.onStatus?("Spotify 授權失敗，請再試一次")
                }
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        authSession = session
        session.start()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        return window ?? ASPresentationAnchor()
    }

    private func exchangeCode(_ code: String, clientID: String) {
        guard let verifier = pendingCodeVerifier else { return }
        pendingCodeVerifier = nil
        requestToken(parameters: [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ]) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.onBackgroundAuthChange?(self.hasBackgroundAuth)
                self.onStatus?("背景自動連接已啟用，正在連接 Spotify App…")
                self.lastConnectAttempt = nil
                self.connect(clientID: clientID)
            case .failure(_):
                // Keep the old path working even if PKCE is rejected
                // (e.g. dashboard settings); it just cannot renew in
                // the background.
                self.onStatus?("背景授權失敗，改用一般連接…")
                if let remote = self.appRemote {
                    self.authorize(remote)
                } else {
                    self.connect(clientID: clientID, interactive: false)
                }
            }
        }
    }

    private func refreshAccessToken(clientID: String, completion: @escaping (Bool) -> Void) {
        guard let refreshToken = UserDefaults.standard.string(forKey: "spotifyRefreshToken"),
              !refreshToken.isEmpty, !isRefreshingToken else {
            completion(false)
            return
        }
        isRefreshingToken = true
        onStatus?("正在背景續期 Spotify 授權…")
        requestToken(parameters: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ]) { [weak self] result in
            guard let self else { return }
            self.isRefreshingToken = false
            switch result {
            case .success:
                completion(true)
            case .failure(let invalidGrant):
                if invalidGrant {
                    // Refresh token revoked/expired: only a fresh
                    // interactive authorization can fix this.
                    UserDefaults.standard.removeObject(forKey: "spotifyRefreshToken")
                    self.onBackgroundAuthChange?(false)
                }
                completion(false)
            }
        }
    }

    private enum TokenResult {
        case success
        /// `invalidGrant` is true when Spotify definitively rejected
        /// the refresh token, false for transient network failures.
        case failure(invalidGrant: Bool)
    }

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

    private func requestToken(parameters: [String: String], completion: @escaping (TokenResult) -> Void) {
        guard let url = URL(string: "https://accounts.spotify.com/api/token") else {
            completion(.failure(invalidGrant: false))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = parameters
            .map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8)
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200, let data,
                   let token = try? JSONDecoder().decode(TokenResponse.self, from: data) {
                    UserDefaults.standard.set(token.accessToken, forKey: "spotifyRemoteToken")
                    UserDefaults.standard.set(
                        Date().timeIntervalSince1970 + Double(token.expiresIn),
                        forKey: "spotifyTokenExpiry"
                    )
                    if let refreshToken = token.refreshToken, !refreshToken.isEmpty {
                        UserDefaults.standard.set(refreshToken, forKey: "spotifyRefreshToken")
                    }
                    completion(.success)
                } else {
                    completion(.failure(invalidGrant: status == 400))
                }
            }
        }.resume()
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func makeCodeVerifier() -> String {
        let characters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in characters[Int.random(in: 0..<characters.count, using: &generator)] })
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Actively asks the Spotify app for the current player state.
    /// Subscription pushes alone can miss track changes while the app
    /// is in the background, so the view model polls this regularly
    /// and the sync button calls it on demand.
    func refresh() {
        guard isConnected else {
            connect(clientID: clientID)
            return
        }
        appRemote?.playerAPI?.getPlayerState { [weak self] result, _ in
            if let state = result as? SPTAppRemotePlayerState {
                self?.playerStateDidChange(state)
            }
        }
    }

    /// Handles the redirect back from the Spotify app (built-in
    /// authorization path).
    func handle(url: URL) {
        guard let appRemote else { return }
        guard let parameters = appRemote.authorizationParameters(from: url) else { return }
        if let token = parameters[SPTAppRemoteAccessTokenKey] {
            UserDefaults.standard.set(token, forKey: "spotifyRemoteToken")
            UserDefaults.standard.removeObject(forKey: "spotifyTokenExpiry")
            appRemote.connectionParameters.accessToken = token
            onStatus?("授權成功，正在連接 Spotify App…")
            lastConnectAttempt = Date()
            isConnecting = true
            appRemote.connect()
        } else if let error = parameters[SPTAppRemoteErrorDescriptionKey] {
            onStatus?("Spotify 授權失敗：\(error)")
        }
    }

    // MARK: SPTAppRemoteDelegate

    func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        isConnected = true
        isConnecting = false
        triedSavedToken = false
        savedTokenFailures = 0
        onConnectionChange?(true)
        onStatus?("已連接 Spotify App，等待播放狀態…")
        appRemote.playerAPI?.delegate = self
        appRemote.playerAPI?.subscribe(toPlayerState: { [weak self] _, error in
            if let error {
                self?.onStatus?("訂閱播放狀態失敗：\(error.localizedDescription)")
            }
        })
    }

    func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        isConnected = false
        isConnecting = false
        onConnectionChange?(false)
        if triedSavedToken {
            // A failed attempt usually means Spotify is not awake
            // yet, not that the token is bad. Clearing a still-valid
            // token here would make every retry mint a fresh one
            // (a token-endpoint call every few seconds while waiting
            // for playback, risking rate limits). Keep retrying the
            // same token; only after several failures assume it was
            // rejected and clear it so the next attempt refreshes
            // silently instead of app-switching for re-authorization,
            // which cannot work locked in the background.
            triedSavedToken = false
            savedTokenFailures += 1
            let expiry = UserDefaults.standard.double(forKey: "spotifyTokenExpiry")
            let knownValid = expiry > Date().timeIntervalSince1970 + 60
            if !knownValid || savedTokenFailures >= 2 {
                savedTokenFailures = 0
                UserDefaults.standard.removeObject(forKey: "spotifyRemoteToken")
                UserDefaults.standard.removeObject(forKey: "spotifyTokenExpiry")
            }
            onStatus?(hasBackgroundAuth
                ? "連接 Spotify App 失敗（\(error?.localizedDescription ?? "未知錯誤")），自動重試…"
                : "Spotify 授權已過期，請開啟 App 啟用背景自動連接")
        } else {
            onStatus?("連接 Spotify App 失敗：\(error?.localizedDescription ?? "未知錯誤")")
        }
    }

    func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        isConnected = false
        isConnecting = false
        onConnectionChange?(false)
        onStatus?("已與 Spotify App 斷線，等待自動重連…")
    }

    // MARK: SPTAppRemotePlayerStateDelegate

    func playerStateDidChange(_ playerState: SPTAppRemotePlayerState) {
        let track = playerState.track
        onTrack?(NowPlaying(
            trackID: track.uri,
            title: track.name,
            artist: track.artist.name,
            album: track.album.name,
            durationMs: Int(track.duration),
            progressMs: playerState.playbackPosition,
            isPlaying: !playerState.isPaused,
            sampledAt: Date()
        ))
    }
}
