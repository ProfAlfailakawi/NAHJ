import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Starts, updates and ends the approvals Live Activity from the app itself. Local only: no push token, no server.
/// It runs while at least one approval request really waits for this person (from the list the Today screen
/// already loaded) and ends as soon as none does. iOS limits what an app can do here: a local activity can only be
/// started while the app is in the foreground, so it appears the next time the person opens the app with a request
/// waiting; it is refreshed whenever the screen reloads, and the system ends it by itself after eight hours.
@MainActor
enum NahjLive {
    static func sync(_ state: NahjLiveState?) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        guard let state, ActivityAuthorizationInfo().areActivitiesEnabled else { end(); return }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(NahjLiveRules.staleAfter))
        let all = Activity<NahjLiveAttributes>.activities
        // An ended or dismissed activity can linger in the list; it is never shown again, so start afresh.
        for gone in all where gone.activityState == .ended || gone.activityState == .dismissed { Task { await gone.end(nil, dismissalPolicy: .immediate) } }
        // A stale one (no refresh for three hours) is still the person's activity: refresh it rather than flash a new one.
        let running = all.filter { $0.activityState == .active || $0.activityState == .stale }
        if let current = running.first {
            for extra in running.dropFirst() { Task { await extra.end(nil, dismissalPolicy: .immediate) } }
            // The stale date moves forward on every refresh, so an identical state is still re-published.
            Task { await current.update(content) }
        } else {
            do { _ = try Activity.request(attributes: NahjLiveAttributes(), content: content, pushType: nil) }
            catch { NSLog("[Live] request failed: %@", String(describing: error)) }
        }
        #endif
    }

    /// Nothing waits any more, or the person signed out: nothing stays on the Lock Screen.
    static func end() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        for a in Activity<NahjLiveAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        #endif
    }
}
