import Foundation
import SpotifyiOS
import AuthenticationServices
import CryptoKit
import UIKit

/// Talks directly to the Spotify app on this device through Spotify's
/// official iOS SDK (App Remote). Player state (track + playback
/// position) comes over local IPC, not the Web API, so it may work
/// without Premium: Premium is only required to play a chosen track
/// on demand. Whether Spotify still gates authorization for a
/// Development Mode app whose owner has no Premium is what this
/// build tests on device.
final class SpotifyRemoteService: NSObject, SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate {
    var onTrack: ((NowPlaying) -> Void)?
    var onStatus: ((String) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private(set) var isConnected = false
    var connectMethod = "舊方法授權"
    var authSession: ASWebAuthenticationSession?
    private var appRemote: SPTAppRemote?
    private var triedSavedToken = false

    static let redirectURI = "carplaylyrics://callback"

    var clientID: String {
        get { UserDefaults.standard.string(forKey: "spotifyClientID") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "spotifyClientID") }
    }

    /// Opens the Spotify app for authorization. Spotify redirects back
    /// to carplaylyrics://callback, handled in `handle(url:)`.
    func connect(clientID: String) {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onStatus?("請先填入 Spotify Client ID")
            return
        }
        guard let redirectURL = URL(string: Self.redirectURI) else { return }
        let configuration = SPTConfiguration(clientID: trimmed, redirectURL: redirectURL)
        configuration.playURI = ""
        let remote = SPTAppRemote(configuration: configuration, logLevel: .error)
        remote.delegate = self
        appRemote = remote
        // Reuse the last authorization token first so launching the app
        // does not bounce through the Spotify app every time.
        if let token = UserDefaults.standard.string(forKey: "spotifyRemoteToken"), !token.isEmpty {
            triedSavedToken = true
            remote.connectionParameters.accessToken = token
            onStatus?("正在連接 Spotify App…")
            remote.connect()
        } else {
            authorize(remote)
        }
    }

    private func authorize(_ remote: SPTAppRemote) {
        onStatus?("正在開啟 Spotify 授權…")
        remote.authorizeAndPlayURI("") { [weak self] success in
            if !success {
                self?.onStatus?("無法開啟 Spotify App，請確認已安裝並登入")
            }
        }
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

    /// Handles the redirect back from the Spotify app.
    func handle(url: URL) {
        guard let appRemote else { return }
        guard let parameters = appRemote.authorizationParameters(from: url) else { return }
        if let token = parameters[SPTAppRemoteAccessTokenKey] {
            UserDefaults.standard.set(token, forKey: "spotifyRemoteToken")
            appRemote.connectionParameters.accessToken = token
            onStatus?("授權成功，正在連接 Spotify App…")
            appRemote.connect()
        } else if let error = parameters[SPTAppRemoteErrorDescriptionKey] {
            onStatus?("Spotify 授權失敗：\(error)")
        }
    }

    // MARK: SPTAppRemoteDelegate

    func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        isConnected = true
        onConnectionChange?(true)
        onStatus?("已連接 Spotify App（\(connectMethod)），等待播放狀態…")
        appRemote.playerAPI?.delegate = self
        appRemote.playerAPI?.subscribe(toPlayerState: { [weak self] _, error in
            if let error {
                self?.onStatus?("訂閱播放狀態失敗：\(error.localizedDescription)")
            }
        })
    }

    func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        isConnected = false
        onConnectionChange?(false)
        if triedSavedToken {
            // Saved token expired: fall back to full authorization once.
            triedSavedToken = false
            UserDefaults.standard.removeObject(forKey: "spotifyRemoteToken")
            authorize(appRemote)
        } else {
            onStatus?("連接 Spotify App 失敗：\(error?.localizedDescription ?? "未知錯誤")")
        }
    }

    func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        isConnected = false
        onConnectionChange?(false)
        onStatus?("已與 Spotify App 斷線，點「連接 Spotify App」重新連接")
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


extension SpotifyRemoteService: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
    func testRefreshConnect(clientID: String) {
        appRemote?.disconnect()
        isConnected = false
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { onStatus?("續期測試：請先填 Client ID"); return }
        if let rt = UserDefaults.standard.string(forKey: "spotifyRefreshToken"), !rt.isEmpty {
            onStatus?("續期測試：用續期鑰匙換新通行證…")
            refreshToken(rt, clientID: trimmed)
        } else {
            onStatus?("續期測試：開啟授權…")
            startPKCE(clientID: trimmed)
        }
    }
    private func startPKCE(clientID: String) {
        let verifier = (0..<64).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~".randomElement()! }.reduce("") { $0 + String($1) }
        UserDefaults.standard.set(verifier, forKey: "pkceVerifier")
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = Data(digest).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [.init(name:"client_id",value:clientID),.init(name:"response_type",value:"code"),.init(name:"redirect_uri",value:Self.redirectURI),.init(name:"code_challenge_method",value:"S256"),.init(name:"code_challenge",value:challenge),.init(name:"scope",value:"app-remote-control streaming user-read-playback-state")]
        let session = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: "carplaylyrics") { [weak self] url, error in
            guard let self else { return }
            if let error { self.onStatus?("續期測試授權取消/失敗：\(error.localizedDescription)"); return }
            guard let url, let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where:{$0.name=="code"})?.value else { self.onStatus?("續期測試：未取得授權碼"); return }
            self.exchangeCode(code, clientID: clientID)
        }
        authSession = session
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        session.start()
    }
    private func exchangeCode(_ code: String, clientID: String) {
        let verifier = UserDefaults.standard.string(forKey: "pkceVerifier") ?? ""
        postToken(body: ["grant_type":"authorization_code","code":code,"redirect_uri":Self.redirectURI,"client_id":clientID,"code_verifier":verifier], clientID: clientID)
    }
    private func refreshToken(_ rt: String, clientID: String) {
        postToken(body: ["grant_type":"refresh_token","refresh_token":rt,"client_id":clientID], clientID: clientID)
    }
    private func postToken(body: [String:String], clientID: String) {
        var req = URLRequest(url: URL(string:"https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = body.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? $0.value)" }.joined(separator:"&").data(using:.utf8)
        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error { self.onStatus?("續期測試換證失敗：\(error.localizedDescription)"); return }
                guard let data, let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { self.onStatus?("續期測試換證失敗：回應無法解析"); return }
                if let rt = obj["refresh_token"] as? String { UserDefaults.standard.set(rt, forKey:"spotifyRefreshToken") }
                guard let token = obj["access_token"] as? String else { self.onStatus?("續期測試換證失敗：\(obj["error_description"] as? String ?? obj["error"] as? String ?? "未知")"); return }
                self.connectMethod = "續期換證"
                self.onStatus?("續期測試：已換新通行證，嘗試連接 Spotify…")
                guard let redirectURL = URL(string: Self.redirectURI) else { return }
                let config = SPTConfiguration(clientID: clientID, redirectURL: redirectURL)
                config.playURI = ""
                let remote = SPTAppRemote(configuration: config, logLevel: .error)
                remote.delegate = self
                self.appRemote = remote
                self.triedSavedToken = false
                remote.connectionParameters.accessToken = token
                remote.connect()
            }
        }.resume()
    }
}
