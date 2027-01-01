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
            LyricsCardView(
                previousLine: state.previousLine,
                currentLine: state.currentLine,
                nextLine: state.nextLine,
                fontSize: state.fontSize,
                centered: activityFamily == .small ? true : state.centered,
                lineIndex: state.lineIndex,
                sideLineRatio: state.sideLineRatio
            )
            .overlay(alignment: .bottomTrailing) {
                if activityFamily != .small {
                    HStack(spacing: 6) {
                        if !state.updatedAtText.isEmpty {
                            Text(state.updatedAtText)
                                .font(.caption2).monospacedDigit()
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.thinMaterial, in: Capsule())
                        }
                        Button(intent: SyncLyricsIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2)
                            .padding(4)
                            .background(.thinMaterial, in: Circle())
                    }
                        .buttonStyle(.plain)
                    }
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
    @ViewBuilder
    private func currentLine(_ state: LyricsActivityAttributes.ContentState, centered: Bool) -> some View {
        CurrentLyricText(text: state.currentLine, fontSize: state.fontSize, centered: centered)
            .id("current-\(state.lineIndex)")
            .transition(.move(edge: .bottom).combined(with: .opacity))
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
