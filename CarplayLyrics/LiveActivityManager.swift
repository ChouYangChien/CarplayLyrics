import ActivityKit
import Foundation
import UIKit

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
    var onUserDismiss: (() -> Void)?
    var forceNextUpdate = false
    /// True while we end the activity ourselves (recreate path), so the
    /// state observer does not mistake it for a user swipe-dismiss.
    private var endingOurselves = false
    private var updateInFlight = false
    private var pendingState: LyricsActivityAttributes.ContentState?
    private let minUpdateInterval: TimeInterval = 0.4
    private(set) var lastSentLineIndex: Int?
    private(set) var updateCount = 0
    private(set) var lastUpdateDurationMs: Int?
    private(set) var lastUpdateAt: Date?
    var isActive: Bool { activity?.activityState == .active }
    var systemLineIndex: Int? { activity?.content.state.lineIndex }
    var activityStateLabel: String {
        guard let state = activity?.activityState else { return "未建立" }
        switch state {
        case .active: return "active"
        case .stale: return "stale"
        case .ended: return "ended"
        case .dismissed: return "dismissed"
        @unknown default: return "unknown"
        }
    }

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

        // If the system marked our activity stale/ended, drop the
        // reference so it gets recreated below instead of updating a
        // dead activity forever (CarPlay card frozen while the app
        // preview keeps updating). A user swipe-dismiss sets
        // userEnabled=false first, so this does not resurrect that.
        // Only recreate in the foreground: requesting a new activity
        // while locked/background can be refused, which would leave
        // no card at all. In the background keep updating the stale
        // activity instead.
        if let activity, activity.activityState != .active,
           UIApplication.shared.applicationState == .active {
            self.activity = nil
            lastState = nil
        }

        // If the app process was relaunched (e.g. by the Shortcuts
        // automation) while a Live Activity is already running, adopt
        // that activity instead of requesting a second one; the
        // in-memory reference does not survive process death.
        if activity == nil,
           let existing = Activity<LyricsActivityAttributes>.activities
               .first(where: { $0.activityState == .active }) {
            activity = existing
            lastState = nil
            lastTrackID = track.trackID
            observeState()
            onStateChange?(true)
        }

        if activity == nil {
            await end()
            let attributes = LyricsActivityAttributes(
                trackTitle: track.title,
                artistName: track.artist
            )
            do {
                activity = try Activity.request(
                    attributes: attributes,
                    content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(300), relevanceScore: 100),
                    pushType: nil
                )
                lastTrackID = track.trackID
                lastState = state
                lastSentLineIndex = state.lineIndex
                updateCount += 1
                lastUpdateDurationMs = nil
                lastUpdateAt = Date()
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
        let forced = forceNextUpdate
        forceNextUpdate = false

        // Serialize + coalesce: one update in flight at a time; newer
        // states arriving meanwhile replace the pending one so we do
        // not double-send or stall behind stale updates.
        if updateInFlight {
            pendingState = state
            return
        }
        updateInFlight = true
        defer { updateInFlight = false }
        var toSend: LyricsActivityAttributes.ContentState? = state
        var bypassThrottle = forced
        while let current = toSend {
            pendingState = nil
            if !bypassThrottle, let lastAt = lastUpdateAt {
                let elapsed = Date().timeIntervalSince(lastAt)
                if elapsed < minUpdateInterval {
                    let waitNs = UInt64((minUpdateInterval - elapsed) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: waitNs)
                    // If a newer state arrived while waiting, send only the newest.
                    if let newer = pendingState {
                        toSend = newer
                        bypassThrottle = false
                        continue
                    }
                }
            }
            bypassThrottle = false
            guard let active = activity else { break }
            let startedAt = Date()
            await active.update(
                ActivityContent(state: current, staleDate: Date().addingTimeInterval(300), relevanceScore: 100)
            )
            let finishedAt = Date()
            lastUpdateDurationMs = Int(finishedAt.timeIntervalSince(startedAt) * 1000)
            lastUpdateAt = finishedAt
            lastState = current
            lastSentLineIndex = current.lineIndex
            updateCount += 1
            toSend = pendingState
        }
    }

    func end() async {
        endingOurselves = true
        defer { endingOurselves = false }
        // End every running activity, including one this process did
        // not create (see adoption in show()).
        for running in Activity<LyricsActivityAttributes>.activities {
            await running.end(nil, dismissalPolicy: .immediate)
        }
        guard activity != nil else {
            lastState = nil
            lastTrackID = nil
            onStateChange?(false)
            return
        }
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
                    if !self.endingOurselves {
                        self.userEnabled = false
                        self.onUserDismiss?()
                    }
                    self.onStateChange?(false)
                } else if state == .active {
                    self.onStateChange?(true)
                }
            }
        }
    }
}

// Build retrigger after queue cancellation.

// Build retrigger after queue cancellation (v90).

// Build retrigger after queue cancellation (v91).

// Build retrigger after queue cancellation (v96).
