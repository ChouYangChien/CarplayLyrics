import UIKit
import SwiftUI

@main
struct CarplayLyricsApp: App {
    init() {
        // Start immediately so auto-connect, background keep-alive and
        // the Live Activity sync button work even when the system
        // launches the app in the background for an intent.
        // A background cold launch is for an intent (e.g. stop sync);
        // starting everything first would revive what it stops.
        // Foreground launches start via ContentView.
        if UIApplication.shared.applicationState != .background {
            PlaybackViewModel.shared.start()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: PlaybackViewModel.shared)
        }
    }
}
