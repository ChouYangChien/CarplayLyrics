import ActivityKit
import Foundation

/// Shared between the app and the widget extension.
/// On iOS 26, this same Live Activity is presented by the system on the
/// CarPlay Dashboard (and as a banner when the Dashboard is not visible).
struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var previousLine2: String
        var previousLine: String
        var currentLine: String
        var nextLine: String
        var nextLine2: String
        var isPlaying: Bool
        /// Point size for the current line; surrounding lines scale down.
        var fontSize: Double
        var centered: Bool
        /// Index of the current line, used to animate line changes.
        var lineIndex: Int
    }

    var trackTitle: String
    var artistName: String
}
