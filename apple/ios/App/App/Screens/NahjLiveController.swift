import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Starts, updates and ends the approvals Live Activity. The app starts it while at least one approval request really
/// waits for this person (from the list the Today screen already loaded) and refreshes it on every load. It also hands
/// the card's push token to the server, which then updates it on every new request and every decision, and ends it when
/// none waits, while the app sleeps (server/nativePush.ts: inside those requests, no timer). Counts only.
@MainActor
enum NahjLive {
    static func sync(_ state: NahjLiveState?) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        guard let state, ActivityAuthorizationInfo().areActivitiesEnabled else { end(); return }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(NahjLiveRules.staleAfter))
        let all = Activity<NahjLiveAttributes>.activities
        // An ended or dismissed activity can linger in the list; it is never shown again, so start afresh.
        for gone in all where gone.activityState == .ended || gone.activityState == .dismissed { forgetToken(gone.id); Task { await gone.end(nil, dismissalPolicy: .immediate) } }
        // A stale one (no refresh for three hours) is still the person's activity: refresh it rather than flash a new one.
        let running = all.filter { $0.activityState == .active || $0.activityState == .stale }
        if let current = running.first {
            for extra in running.dropFirst() { forgetToken(extra.id); Task { await extra.end(nil, dismissalPolicy: .immediate) } }
            // The stale date moves forward on every refresh, so an identical state is still re-published.
            Task { await current.update(content) }
        } else {
            do { watch(try Activity.request(attributes: NahjLiveAttributes(), content: content, pushType: .token), arabic: state.arabic) }
            catch { NSLog("[Live] request failed: %@", String(describing: error)) }
        }
        #endif
    }

    /// Nothing waits any more, or the person signed out: nothing stays on the Lock Screen.
    static func end() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        for a in Activity<NahjLiveAttributes>.activities { forgetToken(a.id); Task { await a.end(nil, dismissalPolicy: .immediate) } }
        #endif
    }

    // MARK: Push tokens

    private static var tokens: [String: String] = [:]
    private static var watched: Set<String> = []

    /// From launch: every running card (one started before this launch, too) gives its token again.
    static func observe() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        for a in Activity<NahjLiveAttributes>.activities where a.activityState == .active || a.activityState == .stale {
            watch(a, arabic: a.content.state.arabic)
        }
        #endif
    }

    #if canImport(ActivityKit)
    @available(iOS 16.2, *)
    private static func watch(_ a: Activity<NahjLiveAttributes>, arabic: Bool) {
        guard !watched.contains(a.id) else { return }
        watched.insert(a.id)
        Task { @MainActor in
            for await data in a.pushTokenUpdates {
                let token = NahjLiveMenu.hex(data)
                guard tokens[a.id] != token else { continue }
                tokens[a.id] = token
                try? await NahjNative.shared.api.sendIgnoringBody("POST", "/api/push/live-activity", json: NahjLiveMenu.tokenBody(token: token, arabic: arabic, end: false))
            }
            watched.remove(a.id)
        }
    }
    #endif

    /// The app ended this card: the server stops sending to it.
    private static func forgetToken(_ id: String) {
        guard let token = tokens.removeValue(forKey: id) else { return }
        Task { try? await NahjNative.shared.api.sendIgnoringBody("POST", "/api/push/live-activity", json: NahjLiveMenu.tokenBody(token: token, arabic: true, end: true)) }
    }
}
