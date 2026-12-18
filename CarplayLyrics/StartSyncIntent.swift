import AppIntents
import Foundation

/// Shortcuts action: start lyric sync in the background without
/// opening the app or unlocking the phone. Intended for a Shortcuts
/// automation "When CarPlay connects -> Start lyric sync".
///
/// Must conform to LiveActivityIntent, not plain AppIntent: ActivityKit
/// only allows starting a Live Activity from the background inside a
/// LiveActivityIntent's perform(). As a plain AppIntent the
/// Activity.request in LiveActivityManager.show() throws while the app
/// is backgrounded, so the automation silently did nothing (v59).
struct StartSyncIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "開始同步歌詞"
    static var description = IntentDescription("在背景連接 Spotify 並開啟歌詞即時動態，不需要開啟 App 或解鎖手機。適合捷徑自動化「連上 CarPlay 時」執行。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        // The Live Activity must be requested while still inside this
        // LiveActivityIntent; startFromShortcut() does that and stays
        // alive briefly for the Spotify connection to land.
        await PlaybackViewModel.shared.startFromShortcut()
        return .result()
    }
}

struct CarplayLyricsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSyncIntent(),
            phrases: ["用 \(.applicationName) 開始同步歌詞"],
            shortTitle: "開始同步歌詞",
            systemImageName: "music.note"
        )
    }
}
