import AppIntents
import Foundation

/// Shortcuts action: stop lyric sync in the background without opening
/// the app or unlocking the phone. Intended for a Shortcuts automation
/// "When CarPlay disconnects -> Stop lyric sync". Ends the Live
/// Activity and stops keep-alives/polling; no Spotify authorization is
/// needed, so it works locked in the background.
struct StopSyncIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "停止同步歌詞"
    static var description = IntentDescription("在背景關閉歌詞即時動態並停止背景保持，不需要開啟 App 或解鎖手機。適合捷徑自動化「斷開 CarPlay 時」執行。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await PlaybackViewModel.shared.stopFromShortcut()
        return .result()
    }
}

struct CarplayLyricsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StopSyncIntent(),
            phrases: ["用 \(.applicationName) 停止同步歌詞"],
            shortTitle: "停止同步歌詞",
            systemImageName: "music.note"
        )
    }
}
