import AppIntents
import Foundation

/// Shortcuts action: start lyric sync in the background without
/// opening the app or unlocking the phone. Intended for a Shortcuts
/// automation "When CarPlay connects -> Start lyric sync".
struct StartSyncIntent: AppIntent {
    static var title: LocalizedStringResource = "開始同步歌詞"
    static var description = IntentDescription("在背景連接 Spotify 並開啟歌詞即時動態，不需要開啟 App 或解鎖手機。適合捷徑自動化「連上 CarPlay 時」執行。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        let viewModel = PlaybackViewModel.shared
        viewModel.start()
        await viewModel.setLiveActivityEnabled(true)
        // Stay awake briefly so the Spotify connection and first
        // lyrics update can finish before iOS suspends the app.
        try? await Task.sleep(for: .seconds(6))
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
