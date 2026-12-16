import AppIntents
import Foundation

/// Live Activity button intent. Runs in the app process; posts a Darwin
/// notification the app observes to force a playback/lyrics resync.
struct SyncLyricsIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "強制同步歌詞"
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("com.github.chouyangchien.carplaylyrics.sync" as CFString),
            nil, nil, true
        )
        // Keep the app process awake briefly so the resync (Spotify
        // read + lyrics fetch + Live Activity update) can finish
        // before iOS suspends it again.
        try? await Task.sleep(for: .seconds(4))
        return .result()
    }
}
