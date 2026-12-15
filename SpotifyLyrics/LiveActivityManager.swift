import ActivityKit
import Foundation

/// Owns the single lyrics Live Activity. The same activity renders on the
/// Lock Screen / Dynamic Island, and on iOS 26 the system also presents it
/// on the CarPlay Dashboard.
@MainActor
final class LiveActivityManager {
    private var activity: Activity<LyricsActivityAttributes>?
    private var lastState: LyricsActivityAttributes.ContentState?
    private var lastTrackID: String?

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func show(track: NowPlaying, state: LyricsActivityAttributes.ContentState) async {
        guard isSupported else { return }

        if activity == nil || lastTrackID != track.trackID {
            await end()
            let attributes = LyricsActivityAttributes(
                trackTitle: track.title,
                artistName: track.artist
            )
            do {
                activity = try Activity.request(
                    attributes: attributes,
                    content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(60)),
                    pushType: nil
                )
                lastTrackID = track.trackID
                lastState = state
            } catch {
                activity = nil
            }
            return
        }

        // Only push an update when something visible actually changed
        // (a new lyric line, play/pause), not on every progress tick.
        guard state.currentLine != lastState?.currentLine
                || state.nextLine != lastState?.nextLine
                || state.isPlaying != lastState?.isPlaying
        else { return }

        lastState = state
        await activity?.update(
            ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
        )
    }

    func end() async {
        guard let activity else { return }
        await activity.end(nil, dismissalPolicy: .immediate)
        self.activity = nil
        lastState = nil
        lastTrackID = nil
    }
}
