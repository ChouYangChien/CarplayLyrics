import SwiftUI

@main
struct CarplayLyricsApp: App {
    init() {
        // Start immediately so auto-connect, background keep-alive and
        // the Live Activity sync button work even when the system
        // launches the app in the background for an intent.
        PlaybackViewModel.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: PlaybackViewModel.shared)
        }
    }
}
