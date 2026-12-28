import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Lock Screen / Dynamic Island presentation. On iOS 26 the system reuses
/// this Live Activity on the CarPlay Dashboard, so the current lyric line is
/// deliberately large and the layout stays glanceable.
struct LyricsLiveActivity: Widget {
    @Environment(\.activityFamily) private var activityFamily
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            // Lock Screen, StandBy, and CarPlay Dashboard:
            // five lyric lines, no title/artist, no progress bar.
            let state = context.state
            if activityFamily == .small {
                // CarPlay Dashboard / small family: three centered lines.
                VStack(spacing: 4) {
                    if !isSuperLong(state) {
                        lyricLine(state.previousLine, size: state.fontSize * 0.68, opacity: 0.65, centered: true)
                    }
                    currentLine(state, centered: true, compactTransition: true)
                    if !isSuperLong(state) {
                        lyricLine(state.nextLine, size: state.fontSize * 0.68, opacity: 0.8, centered: true)
                    }
                }
                .animation(.easeInOut(duration: 0.15), value: state.lineIndex)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            } else {
            let alignment: HorizontalAlignment = state.centered ? .center : .leading
            VStack(alignment: alignment, spacing: 4) {
                // Keyed by line index so each change animates upward
                // instead of replacing the whole view at once.
                if !isSuperLong(state) {
                    lyricLine(state.previousLine, size: state.fontSize * 0.68, opacity: 0.65, centered: state.centered)
                }
                currentLine(state, centered: state.centered, compactTransition: false)
                if !isSuperLong(state) {
                    lyricLine(state.nextLine, size: state.fontSize * 0.68, opacity: 0.8, centered: state.centered)
                }
            }
            .animation(.easeInOut(duration: 0.45), value: state.lineIndex)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 34)
            .overlay(alignment: .bottomTrailing) {
                Button(intent: SyncLyricsIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption2)
                        .padding(4)
                        .background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
            }
            }
            // No custom tint: use the system default Live Activity colors.
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "music.note")
                        .foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.attributes.trackTitle)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text(context.attributes.artistName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 2) {
                        Text(context.state.currentLine)
                            .font(.headline)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        if !context.state.nextLine.isEmpty {
                            Text(context.state.nextLine)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            } compactLeading: {
                Image(systemName: "music.note")
                    .foregroundStyle(.green)
            } compactTrailing: {
                Text(context.state.currentLine)
                    .font(.caption2)
                    .lineLimit(1)
            } minimal: {
                Image(systemName: "music.note")
                    .foregroundStyle(.green)
            }
        }
        .supplementalActivityFamilies([.small])
    }


    /// Current line: shrink to fit one line, but no smaller than 70%;
    /// lines too long even at 70% wrap to two lines instead of
    /// shrinking until unreadable or truncating with an ellipsis.
    /// Width is estimated by character weight (CJK = 1, ASCII = 0.55)
    /// against the card capacity at the chosen font size.
    private func isSuperLong(_ state: LyricsActivityAttributes.ContentState) -> Bool {
        let weight = state.currentLine.reduce(0.0) { $0 + ($1.isASCII ? 0.55 : 1.0) }
        return weight > 430.0 / (state.fontSize * 0.7) * 2
    }

    @ViewBuilder
    private func currentLine(_ state: LyricsActivityAttributes.ContentState, centered: Bool, compactTransition: Bool) -> some View {
        let weight = state.currentLine.reduce(0.0) { $0 + ($1.isASCII ? 0.55 : 1.0) }
        let capacityAt70 = 430.0 / (state.fontSize * 0.7)
        Text(state.currentLine)
            .id("current-\(state.lineIndex)")
            .transition(compactTransition ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .font(.system(size: state.fontSize, weight: .bold))
            .lineLimit(weight > capacityAt70 * 2 ? 3 : weight > capacityAt70 ? 2 : 1)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(centered ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }

    @ViewBuilder
    private func lyricLine(_ text: String, size: Double, opacity: Double, centered: Bool) -> some View {
        // Always render (blank when empty) so the card keeps a constant
        // three-line height; otherwise CarPlay scales two-line states up.
        if true {
            Text(text.isEmpty ? " " : text)
                .font(.system(size: size))
                .foregroundStyle(.primary.opacity(opacity))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .multilineTextAlignment(centered ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        }
    }
}

// Build retrigger after queue cancellation (v88).
