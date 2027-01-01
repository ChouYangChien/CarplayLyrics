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
        /// Previous/next line size as a fraction of the current line
        /// (0.5-1.0, user setting, default 0.9).
        var sideLineRatio: Double
        /// Send time of this update (HH:mm:ss.SSS), empty when hidden.
        var updatedAtText: String

        enum CodingKeys: String, CodingKey {
            case previousLine2, previousLine, currentLine, nextLine, nextLine2
            case isPlaying, fontSize, centered, lineIndex, sideLineRatio, updatedAtText
        }

        init(previousLine2: String, previousLine: String, currentLine: String,
             nextLine: String, nextLine2: String, isPlaying: Bool,
             fontSize: Double, centered: Bool, lineIndex: Int,
             sideLineRatio: Double = 0.9, updatedAtText: String = "") {
            self.previousLine2 = previousLine2
            self.previousLine = previousLine
            self.currentLine = currentLine
            self.nextLine = nextLine
            self.nextLine2 = nextLine2
            self.isPlaying = isPlaying
            self.fontSize = fontSize
            self.centered = centered
            self.lineIndex = lineIndex
            self.sideLineRatio = sideLineRatio
            self.updatedAtText = updatedAtText
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            previousLine2 = try c.decode(String.self, forKey: .previousLine2)
            previousLine = try c.decode(String.self, forKey: .previousLine)
            currentLine = try c.decode(String.self, forKey: .currentLine)
            nextLine = try c.decode(String.self, forKey: .nextLine)
            nextLine2 = try c.decode(String.self, forKey: .nextLine2)
            isPlaying = try c.decode(Bool.self, forKey: .isPlaying)
            fontSize = try c.decode(Double.self, forKey: .fontSize)
            centered = try c.decode(Bool.self, forKey: .centered)
            lineIndex = try c.decode(Int.self, forKey: .lineIndex)
            // Activities created by older builds have no ratio stored.
            sideLineRatio = try c.decodeIfPresent(Double.self, forKey: .sideLineRatio) ?? 0.9
            updatedAtText = try c.decodeIfPresent(String.self, forKey: .updatedAtText) ?? ""
        }
    }

    var trackTitle: String
    var artistName: String
}
