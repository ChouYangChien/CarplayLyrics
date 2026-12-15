import ActivityKit
import Foundation

/// Shared between the app and the widget extension.
/// On iOS 26, this same Live Activity is presented by the system on the
/// CarPlay Dashboard (and as a banner when the Dashboard is not visible).
struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var currentLine: String
        var nextLine: String
        var isPlaying: Bool
        /// 0...1
        var progress: Double
    }

    var trackTitle: String
    var artistName: String
}
