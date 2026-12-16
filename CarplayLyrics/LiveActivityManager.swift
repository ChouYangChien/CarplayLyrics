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
    private var stateTask: Task<Void, Never>?
    /// False after the user closes the activity (button or swipe);
    /// ticks must not recreate it until they press 開啟.
    private(set) var userEnabled = true
    var onStateChange: ((Bool) -> Void)?
    var forceNextUpdate = false
    var isActive: Bool { activity?.activityState == .active }

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func setUserEnabled(_ enabled: Bool) async {
        userEnabled = enabled
        if !enabled { await end() }
        onStateChange?(isActive)
    }

    func show(track: NowPlaying, state: LyricsActivityAttributes.ContentState) async {
        guard isSupported, userEnabled else { return }

        if activity == nil {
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
                observeState()
                onStateChange?(true)
            } catch {
                activity = nil
            }
            return
        }

        // Keep the same activity across track changes: requesting a new
        // activity is only allowed in the foreground, so ending and
        // re-requesting on track change kills updates while locked.
        // Only push an update when something visible actually changed.
        guard state != lastState || forceNextUpdate else { return }
        forceNextUpdate = false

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
        onStateChange?(false)
    }

    /// Synchronous end for app termination: the main thread is about
    /// to go away, so block briefly until the system acknowledges.
    nonisolated func endAllSync() {
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            for activity in Activity<LyricsActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2)
    }

    /// Watches the system activity state so swiping the Live Activity
    /// away on the Lock Screen is reflected in the app immediately.
    private func observeState() {
        stateTask?.cancel()
        guard let activity else { return }
        stateTask = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard let self else { return }
                if state == .dismissed || state == .ended {
                    self.activity = nil
                    self.lastState = nil
                    self.userEnabled = false
                    self.onStateChange?(false)
                } else if state == .active {
                    self.onStateChange?(true)
                }
            }
        }
    }
}
