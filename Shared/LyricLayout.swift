import Foundation
import SwiftUI

/// Shared lyric layout for the Live Activity (CarPlay / Lock Screen)
/// and the in-app preview, so both render identically.
enum LyricLayout {
    static func weight(of text: String) -> Double {
        text.reduce(0.0) { $0 + ($1.isASCII ? 0.55 : 1.0) }
    }

    /// Rough capacity in weight units for one line at 100% size.
    /// Only used to decide fading prev/next lines, not font size;
    /// ViewThatFits makes the real sizing decision.
    static func isSuperLong(_ text: String, fontSize: Double) -> Bool {
        weight(of: text) > 620.0 / fontSize
    }

    /// Insert a line break near the middle, preferring punctuation or
    /// a space within 35%–65% of the weight, to avoid orphan words.
    static func balancedTwoLines(_ text: String) -> String {
        let chars = Array(text)
        guard chars.count > 8 else { return text }
        let total = weight(of: text)
        var best: (index: Int, distance: Double)?
        var acc = 0.0
        let breakChars: Set<Character> = ["，", "、", ",", ";", "；", "—", " ", "）", ")"]
        for (i, ch) in chars.enumerated() {
            acc += ch.isASCII ? 0.55 : 1.0
            let frac = acc / total
            guard frac >= 0.35, frac <= 0.65, i + 1 < chars.count else { continue }
            if breakChars.contains(ch) {
                let d = abs(frac - 0.5)
                if best == nil || d < best!.distance { best = (i + 1, d) }
            }
        }
        let cut: Int
        if let best {
            cut = best.index
        } else {
            // No punctuation: split at the weight midpoint.
            var a = 0.0
            cut = chars.firstIndex { ch in
                a += ch.isASCII ? 0.55 : 1.0
                return a >= total / 2
            }.map { $0 + 1 } ?? chars.count / 2
        }
        let first = String(chars[..<cut]).trimmingCharacters(in: .whitespaces)
        let second = String(chars[cut...]).trimmingCharacters(in: .whitespaces)
        guard !first.isEmpty, !second.isEmpty else { return text }
        return first + "\n" + second
    }
}

/// Current lyric line: ViewThatFits picks the largest tier that fits
/// the real card width: 100% one line, 90% balanced two lines,
/// 78% two lines, 72% three lines.
struct CurrentLyricText: View {
    let text: String
    let fontSize: Double
    let centered: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tier(scale: 1.0, lines: 1, minScale: 1.0, balanced: false)
            tier(scale: 0.9, lines: 2, minScale: 0.9, balanced: true)
            tier(scale: 0.78, lines: 2, minScale: 0.85, balanced: true)
            tier(scale: 0.72, lines: 3, minScale: 0.8, balanced: false)
        }
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }

    private func tier(scale: Double, lines: Int, minScale: Double, balanced: Bool) -> some View {
        Text(balanced ? LyricLayout.balancedTwoLines(text) : text)
            .font(.system(size: fontSize * scale, weight: .bold))
            .lineLimit(lines)
            .minimumScaleFactor(minScale)
            .multilineTextAlignment(centered ? .center : .leading)
            // Fixed horizontal size on the first three tiers so
            // ViewThatFits measures the ideal (untruncated) width;
            // otherwise a truncating Text always "fits" and the
            // first tier wins with an ellipsis.
            .fixedSize(horizontal: lines < 3, vertical: true)
    }
}

/// The three-line lyric card shared by the Live Activity and the
/// in-app preview. Same view, same padding, same line limits.
struct LyricsCardView: View {
    let previousLine: String
    let currentLine: String
    let nextLine: String
    let fontSize: Double
    let centered: Bool
    let lineIndex: Int
    var sideLineRatio: Double = 0.9

    var body: some View {
        let faded = LyricLayout.isSuperLong(currentLine, fontSize: fontSize)
        VStack(alignment: centered ? .center : .leading, spacing: 4) {
            sideLine(previousLine, opacity: faded ? 0.25 : 0.65)
            CurrentLyricText(text: currentLine, fontSize: fontSize, centered: centered)
                .id("current-\(lineIndex)")
                .transition(.move(edge: .bottom).combined(with: .opacity))
            sideLine(nextLine, opacity: faded ? 0.3 : 0.8)
        }
        .animation(.easeInOut(duration: 0.45), value: lineIndex)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 34)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func sideLine(_ text: String, opacity: Double) -> some View {
        Text(text.isEmpty ? " " : text)
            .font(.system(size: fontSize * sideLineRatio))
            .foregroundStyle(.primary.opacity(opacity))
            .lineLimit(1)
            // Floor at 70%: longer side lines truncate instead of
            // shrinking until unreadable (CarPlay made them tiny).
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(centered ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}

// Build retrigger after queue cancellation (v101).

// Build retrigger after queue cancellation (v102).
