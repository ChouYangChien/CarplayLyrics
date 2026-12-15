import Foundation

@MainActor
final class PlaybackViewModel: ObservableObject {
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var currentLineIndex: Int?
    @Published private(set) var statusMessage = "尚未開始"
    @Published private(set) var isDemoMode = false
    /// Seconds added to the playback position before picking a lyric line.
    /// Positive values show lyrics earlier.
    @Published var lyricOffset: Double = 0
    /// Current-line font size in the Live Activity (pt).
    @Published var lyricFontSize: Double = UserDefaults.standard.object(forKey: "lyricFontSize") as? Double ?? 28 {
        didSet { UserDefaults.standard.set(lyricFontSize, forKey: "lyricFontSize"); tick() }
    }
    @Published var keepAliveEnabled: Bool = UserDefaults.standard.object(forKey: "keepAliveEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(keepAliveEnabled, forKey: "keepAliveEnabled")
            if keepAliveEnabled { keepAlive.start() } else { keepAlive.stop() }
        }
    }
    @Published var lyricsCentered: Bool = UserDefaults.standard.object(forKey: "lyricsCentered") as? Bool ?? true {
        didSet { UserDefaults.standard.set(lyricsCentered, forKey: "lyricsCentered"); tick() }
    }

    let spotify = SpotifyService()
    private let systemNowPlaying = SystemNowPlayingService()
    let remote = SpotifyRemoteService()
    private let keepAlive = BackgroundKeepAlive()

    init() {
        remote.onTrack = { [weak self] track in
            Task { @MainActor in await self?.apply(track) }
        }
        remote.onStatus = { [weak self] message in
            Task { @MainActor in self?.statusMessage = message }
        }
    }

    func connectRemote() {
        remote.connect(clientID: spotify.clientID)
    }

    func handleRemoteURL(_ url: URL) {
        remote.handle(url: url)
    }
    private let lyricsService = LyricsService()
    private let liveActivity = LiveActivityManager()

    private var pollTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var demoStartedAt: Date?

    var currentLine: String {
        guard let index = currentLineIndex, lines.indices.contains(index) else {
            return lines.isEmpty ? "（找不到同步歌詞）" : "♪"
        }
        return lines[index].text.isEmpty ? "♪" : lines[index].text
    }

    var nextLine: String { line(offset: 1) }
    var previousLine: String { line(offset: -1) }
    var previousLine2: String { line(offset: -2) }
    var nextLine2: String { line(offset: 2) }

    private func line(offset: Int) -> String {
        guard let index = currentLineIndex, lines.indices.contains(index + offset) else { return "" }
        let text = lines[index + offset].text
        return text.isEmpty ? "♪" : text
    }

    /// Interpolated playback position in seconds.
    var positionSeconds: Double {
        guard let track = nowPlaying else { return 0 }
        var ms = Double(track.progressMs)
        if track.isPlaying {
            ms += Date().timeIntervalSince(track.sampledAt) * 1000
        }
        return min(max(ms / 1000, 0), Double(track.durationMs) / 1000)
    }

    // MARK: Lifecycle

    func start() {
        if keepAliveEnabled { keepAlive.start() }
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollOnce()
                // 1s polling keeps us close to Spotify's truth; the local
                // clock below interpolates lyric changes between polls.
                try? await Task.sleep(for: .seconds(1))
            }
        }
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        clockTask?.cancel()
        pollTask = nil
        clockTask = nil
    }

    func login() async {
        do {
            try await spotify.login()
            statusMessage = "已登入 Spotify，播放一首歌就會自動顯示歌詞"
            isDemoMode = false
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func logout() async {
        spotify.logout()
        nowPlaying = nil
        lines = []
        currentLineIndex = nil
        await liveActivity.end()
        statusMessage = "已登出"
    }

    // MARK: Demo mode (no Spotify account needed; verifies Live Activity + CarPlay)

    func startDemo() {
        isDemoMode = true
        demoStartedAt = Date()
        lines = [
            LyricLine(startTime: 0, text: "這是示範模式"),
            LyricLine(startTime: 4, text: "歌詞會跟著時間一行一行往前走"),
            LyricLine(startTime: 8, text: "鎖定手機，看看即時動態"),
            LyricLine(startTime: 12, text: "接上 CarPlay，它會出現在儀表板上"),
            LyricLine(startTime: 16, text: "登入 Spotify 後就會換成你正在聽的歌"),
            LyricLine(startTime: 21, text: "♪"),
        ]
        statusMessage = "示範模式播放中"
    }

    func stopDemo() async {
        isDemoMode = false
        nowPlaying = nil
        lines = []
        currentLineIndex = nil
        await liveActivity.end()
        statusMessage = "示範已停止"
    }

    // MARK: Polling

    private func pollOnce() async {
        if isDemoMode {
            pollDemo()
            return
        }
        if remote.isConnected {
            return
        } else if spotify.isLoggedIn {
            do {
                let track = try await spotify.currentlyPlaying()
                await apply(track)
            } catch {
                // e.g. 403 when the app owner has no Premium:
                // fall back to the system Now Playing info.
                if let track = await systemNowPlaying.currentlyPlaying() {
                    await apply(track)
                } else {
                    statusMessage = error.localizedDescription
                }
            }
        } else {
            // No login / no Premium: read the system Now Playing info.
            let track = await systemNowPlaying.currentlyPlaying()
            if track == nil {
                if nowPlaying != nil { await apply(nil) }
                statusMessage = systemNowPlaying.lastDiagnostic
            } else {
                await apply(track)
            }
        }
    }

    private func pollDemo() {
        guard let started = demoStartedAt else { return }
        let elapsed = Date().timeIntervalSince(started)
        let duration: Double = 26
        if elapsed >= duration {
            demoStartedAt = Date() // loop the demo
            return
        }
        nowPlaying = NowPlaying(
            trackID: "demo",
            title: "示範歌曲",
            artist: "SpotifyLyrics",
            album: "Demo",
            durationMs: Int(duration * 1000),
            progressMs: Int(elapsed * 1000),
            isPlaying: true,
            sampledAt: Date()
        )
    }

    private func apply(_ track: NowPlaying?) async {
        guard let track else {
            if nowPlaying != nil {
                nowPlaying = nil
                lines = []
                currentLineIndex = nil
                await liveActivity.end()
            }
            statusMessage = "目前沒有播放歌曲"
            return
        }

        let trackChanged = track.trackID != nowPlaying?.trackID
        nowPlaying = track
        statusMessage = track.isPlaying ? "播放中" : "已暫停"

        if trackChanged {
            lines = []
            currentLineIndex = nil
            lines = await lyricsService.lyrics(for: track)
            if lines.isEmpty {
                statusMessage = "這首歌在 LRCLIB 找不到同步歌詞"
            }
        }
        tick()
    }

    // MARK: Local clock → current line → Live Activity

    private func tick() {
        guard let track = nowPlaying else { return }
        let position = positionSeconds + lyricOffset
        let index = LRCParser.currentIndex(in: lines, at: position)
        if index != currentLineIndex {
            currentLineIndex = index
        }

        let state = LyricsActivityAttributes.ContentState(
            previousLine2: previousLine2,
            previousLine: previousLine,
            currentLine: currentLine,
            nextLine: nextLine,
            nextLine2: nextLine2,
            isPlaying: track.isPlaying,
            fontSize: lyricFontSize,
            centered: lyricsCentered
        )
        Task { await liveActivity.show(track: track, state: state) }
    }
}
