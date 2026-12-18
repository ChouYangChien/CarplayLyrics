import Foundation
import UIKit

@MainActor
final class PlaybackViewModel: ObservableObject {
    static let shared = PlaybackViewModel()
    @Published private(set) var diagnostics = ""
    @Published private(set) var isRemoteConnected = false
    @Published private(set) var backgroundAuthEnabled = false
    @Published private(set) var liveActivityOn = false
    var liveActivitiesEnabled: Bool { liveActivity.isSupported }
    private var tickCount = 0
    private var pausedSince: Date?
    private var reconnectTask: Task<Void, Never>?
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
    @Published var convertToTraditional: Bool = UserDefaults.standard.object(forKey: "convertToTraditional") as? Bool ?? true {
        didSet { UserDefaults.standard.set(convertToTraditional, forKey: "convertToTraditional"); tick() }
    }
    @Published var lyricsCentered: Bool = UserDefaults.standard.object(forKey: "lyricsCentered") as? Bool ?? true {
        didSet { UserDefaults.standard.set(lyricsCentered, forKey: "lyricsCentered"); tick() }
    }

    let remote = SpotifyRemoteService()
    private let bluetoothKeepAlive = BluetoothKeepAlive()
    private let keepAlive = BackgroundKeepAlive()
    private let locationKeepAlive = LocationKeepAlive()
    @Published var locationKeepAliveEnabled: Bool = UserDefaults.standard.object(forKey: "locationKeepAliveEnabled") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(locationKeepAliveEnabled, forKey: "locationKeepAliveEnabled")
            if locationKeepAliveEnabled { locationKeepAlive.start() } else { locationKeepAlive.stop() }
        }
    }
    @Published var keepAliveEnabled: Bool = UserDefaults.standard.object(forKey: "keepAliveEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(keepAliveEnabled, forKey: "keepAliveEnabled")
            if keepAliveEnabled { keepAlive.start() } else { keepAlive.stop() }
        }
    }
    @Published var keepScreenAwake: Bool = UserDefaults.standard.object(forKey: "keepScreenAwake") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(keepScreenAwake, forKey: "keepScreenAwake")
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        }
    }
    @Published var bluetoothKeepAliveEnabled: Bool = UserDefaults.standard.object(forKey: "bluetoothKeepAliveEnabled") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(bluetoothKeepAliveEnabled, forKey: "bluetoothKeepAliveEnabled")
            if bluetoothKeepAliveEnabled { bluetoothKeepAlive.start() } else { bluetoothKeepAlive.stop() }
        }
    }

    init() {
        remote.onTrack = { [weak self] track in
            Task { @MainActor in await self?.apply(track) }
        }
        remote.onStatus = { [weak self] message in
            Task { @MainActor in self?.statusMessage = message }
        }
        remote.onConnectionChange = { [weak self] connected in
            Task { @MainActor in
                guard let self else { return }
                self.isRemoteConnected = connected
                if connected {
                    self.reconnectTask?.cancel()
                } else if !self.remote.clientID.isEmpty {
                    // Auto-reconnect after a drop.
                    self.reconnectTask?.cancel()
                    self.reconnectTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        guard !Task.isCancelled, !self.isRemoteConnected else { return }
                        self.connectRemote()
                    }
                }
            }
        }
        liveActivity.onStateChange = { [weak self] on in
            Task { @MainActor in self?.liveActivityOn = on }
        }
        backgroundAuthEnabled = remote.hasBackgroundAuth
        remote.onBackgroundAuthChange = { [weak self] enabled in
            Task { @MainActor in self?.backgroundAuthEnabled = enabled }
        }
        lyricsCentered = true // fixed center alignment
        // When the user swipes the app away while it is still running
        // (background keep-alive), iOS sends willTerminate; end the
        // Live Activity so it does not linger with stale lyrics.
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.liveActivity.endAllSync()
        }
        NotificationCenter.default.addObserver(
            forName: .forceResyncLyrics, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.forceResync() }
        }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in
                NotificationCenter.default.post(name: .forceResyncLyrics, object: nil)
            },
            "com.github.chouyangchien.carplaylyrics.sync" as CFString,
            nil, .deliverImmediately
        )
    }

    func setLiveActivityEnabled(_ enabled: Bool) async {
        await liveActivity.setUserEnabled(enabled)
        if enabled {
            tick()
        } else {
            // Manually closing the Live Activity also stops all
            // keep-alives and polling so the app goes idle in the
            // background (iOS does not let an app quit itself).
            keepAlive.stop()
            bluetoothKeepAlive.stop()
            locationKeepAlive.stop()
            stop()
        }
        liveActivityOn = liveActivity.isActive
    }

    /// Manual resync: re-read playback state from Spotify and refetch
    /// lyrics for the current track, then update the Live Activity.
    func forceResync() async {
        statusMessage = "正在強制同步…"
        liveActivity.forceNextUpdate = true
        remote.refresh()
        if let track = nowPlaying {
            await lyricsService.clearCache(for: track.trackID)
            lines = await lyricsService.lyrics(for: track)
            currentLineIndex = nil
            tick()
        }
    }

    func connectRemote(interactive: Bool = false) {
        remote.connect(clientID: remote.clientID, interactive: interactive)
    }

    /// One-time authorization storing a refresh token, so the
    /// Shortcuts automation can reconnect locked in the background
    /// even after the app was swiped away.
    func enableBackgroundAuth() {
        remote.enableBackgroundAuth(clientID: remote.clientID)
    }

    /// Entry point for the Shortcuts "開始同步歌詞" action. Runs inside
    /// a LiveActivityIntent, the only background context where
    /// ActivityKit allows starting a Live Activity, so the activity
    /// must be requested before perform() returns. If Spotify has not
    /// delivered a track yet, start with a placeholder card right away
    /// (proving the automation ran) and let polling replace it with
    /// lyrics; then stay in perform() briefly while connecting.
    func startFromShortcut() async {
        start()
        await setLiveActivityEnabled(true)
        tick()
        try? await Task.sleep(for: .seconds(1))
        if !liveActivity.isActive, nowPlaying == nil {
            let placeholder = NowPlaying(
                trackID: "shortcut-placeholder",
                title: "Carplay Lyrics",
                artist: "",
                album: "",
                durationMs: 0,
                progressMs: 0,
                isPlaying: false,
                sampledAt: Date()
            )
            let state = LyricsActivityAttributes.ContentState(
                previousLine2: "",
                previousLine: "",
                currentLine: "♪ 正在連接 Spotify…",
                nextLine: "",
                nextLine2: "",
                isPlaying: false,
                fontSize: lyricFontSize,
                centered: true,
                lineIndex: -1
            )
            await liveActivity.show(track: placeholder, state: state)
            liveActivityOn = liveActivity.isActive
        }
        // Keep perform() alive while the Spotify connection and first
        // lyrics update land (background intents get ~30 s).
        for _ in 0..<24 {
            if nowPlaying != nil, liveActivity.isActive { break }
            tick()
            try? await Task.sleep(for: .milliseconds(500))
        }
        tick()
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
            return lines.isEmpty ? "♪" : "♪"
        }
        return display(lines[index].text)
    }

    var nextLine: String { line(offset: 1) }
    var previousLine: String { line(offset: -1) }
    var previousLine2: String { line(offset: -2) }
    var nextLine2: String { line(offset: 2) }

    private func display(_ text: String) -> String {
        if text.isEmpty { return "♪" }
        return convertToTraditional ? TraditionalChinese.convert(text) : text
    }

    private func line(offset: Int) -> String {
        guard let index = currentLineIndex, lines.indices.contains(index + offset) else { return "" }
        return display(lines[index + offset].text)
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
        UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        if keepAliveEnabled { keepAlive.start() }
        if bluetoothKeepAliveEnabled { bluetoothKeepAlive.start() }
        if locationKeepAliveEnabled { locationKeepAlive.start() }
        // Auto-connect whenever the app comes to the foreground and a
        // Client ID is already saved but we are not connected.
        if !remote.clientID.isEmpty, !remote.isConnected {
            connectRemote()
        }
        // Opening the app re-enables the Live Activity if it is off.
        if !liveActivity.isActive {
            Task { @MainActor in
                await self.setLiveActivityEnabled(true)
            }
        }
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


    // MARK: Demo mode (no Spotify account needed; verifies Live Activity + CarPlay)

    func startDemo() {
        isDemoMode = true
        demoStartedAt = Date()
        lines = [
            LyricLine(startTime: 0, text: "這是示範模式"),
            LyricLine(startTime: 4, text: "歌詞會跟著時間一行一行往前走"),
            LyricLine(startTime: 8, text: "鎖定手機，看看即時動態"),
            LyricLine(startTime: 12, text: "接上 CarPlay，它會出現在儀表板上"),
            LyricLine(startTime: 16, text: "連接 Spotify 後就會換成你正在聽的歌"),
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
        } else if remote.isConnected {
                // Subscription pushes can miss track changes in the
            // background; actively re-reading state every second
            // keeps track, position and pause state correct.
            remote.refresh()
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
            artist: "CarplayLyrics",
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
                statusMessage = "歌詞載入中，自動重試中"
                Task { @MainActor in
                    for delay in [3.0, 8.0, 15.0] {
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        guard self.nowPlaying?.trackID == track.trackID, self.lines.isEmpty else { return }
                        self.lines = await self.lyricsService.lyrics(for: track)
                        if !self.lines.isEmpty {
                            self.statusMessage = track.isPlaying ? "播放中" : "已暫停"
                            self.tick()
                            return
                        }
                    }
                    if self.nowPlaying?.trackID == track.trackID, self.lines.isEmpty {
                        self.statusMessage = "這首歌找不到同步歌詞"
                        self.tick()
                    }
                }
            }
        }
        tick()
    }

    /// Power saving: keep-alives run only while playing; after 60s
    /// paused they stop, and resume automatically on playback.
    private func updateKeepAlivePower() {
        if nowPlaying?.isPlaying == true {
            pausedSince = nil
            if keepAliveEnabled { keepAlive.start() }
            if bluetoothKeepAliveEnabled { bluetoothKeepAlive.start() }
            if locationKeepAliveEnabled { locationKeepAlive.start() }
        } else {
            if pausedSince == nil { pausedSince = Date() }
            if let since = pausedSince, Date().timeIntervalSince(since) > 60 {
                keepAlive.stop()
                bluetoothKeepAlive.stop()
                locationKeepAlive.stop()
            }
        }
    }

    // MARK: Local clock → current line → Live Activity

    private func tick() {
        tickCount += 1
        updateKeepAlivePower()
        if tickCount % 25 == 0 {
            let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
            diagnostics = "\(statusMessage)\n背景狀態：鎖定保持\(keepAliveEnabled ? "開啟" : "關閉")・藍牙\(bluetoothKeepAliveEnabled ? "開啟" : "關閉")・定位\(locationKeepAliveEnabled ? "開啟" : "關閉")\n最後更新 \(time)"
        }
        guard let track = nowPlaying else { return }
        let position = positionSeconds + lyricOffset
        // Intro: hold on the first line. Outro: hold on the last line.
        var index = LRCParser.currentIndex(in: lines, at: position)
        if index == nil, !lines.isEmpty {
            index = position < lines[0].startTime ? 0 : lines.count - 1
        }
        // If the final line is just a music note, hold on the last
        // line that has actual text instead.
        if let current = index, current == lines.count - 1,
           lines[current].text.trimmingCharacters(in: .whitespaces) == "♪",
           current > 0 {
            index = current - 1
        }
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
            centered: lyricsCentered,
            lineIndex: currentLineIndex ?? -1
        )
        Task { await liveActivity.show(track: track, state: state) }
    }
}


extension Notification.Name {
    static let forceResyncLyrics = Notification.Name("forceResyncLyrics")
}
