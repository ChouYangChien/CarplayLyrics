import Foundation
import SpotifyiOS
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
    private(set) var lastStateAt: Date?
    private var appRemote: SPTAppRemote?
    private var triedSavedToken = false

    static let redirectURI = "carplaylyrics://callback"

    func disconnect() {
        appRemote?.disconnect()
        isConnected = false
    }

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
        } else if canAuthorizeInForeground() {
            authorize(remote)
        } else {
            onStatus?("需要回到前景開啟 Spotify 完成授權")
        }
    }

    private func canAuthorizeInForeground() -> Bool {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { UIApplication.shared.applicationState == .active }
        }
        return false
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
        onConnectionChange?(false)
        if triedSavedToken && canAuthorizeInForeground() {
            // Saved token expired: fall back to full authorization once
            // while in the foreground; background failures may be transient
            // IPC errors and cannot complete an app-switch authorization.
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
        let now = Date()
        lastStateAt = now
        let track = playerState.track
        onTrack?(NowPlaying(
            trackID: track.uri,
            title: track.name,
            artist: track.artist.name,
            album: track.album.name,
            durationMs: Int(track.duration),
            progressMs: playerState.playbackPosition,
            isPlaying: !playerState.isPaused,
            sampledAt: now
        ))
    }
}
