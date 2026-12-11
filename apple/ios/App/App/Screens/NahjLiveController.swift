import Foundation
#if canImport(ActivityKit)
import ActivityKit
import WebKit
#endif

/// The approvals Live Activity, on the shared LiveActivityKit. The app starts it while at least one real approval
/// request waits for this person (from the list «اليوم» already loaded); the server keeps it true with the card's push
/// token, and starts it itself for a new high-risk request (iOS 17.2+). The kit owns the life cycle: one card, tokens
/// registered again after a launch, «unregister» that survives a lost connection, a swipe, the system switch.
/// What it shows and when: apple/LIVE_ACTIVITY.md.
@MainActor
enum NahjLive {
    /// A new reading from «اليوم». `newest` is when the latest of those requests was asked.
    static func sync(_ state: NahjLiveState?, newest: Date? = nil) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        NahjLiveHost.shared.sync(NahjNative.shared.demo ? nil : state, newest: newest)
        #endif
    }

    /// Nothing waits any more: nothing stays on the Lock Screen. The server may still start one for a new request.
    static func end() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        NahjLiveHost.shared.endCards()
        #endif
    }

    /// Signed out, another account, or a Focus that hides approvals: the cards go and the server starts no more here.
    static func stop() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        NahjLiveHost.shared.coordinator.endAll()
        NahjLiveHost.shared.coordinator.removeStartRegistration()
        #endif
    }

    /// Who is signed in, their role or language changed.
    static func refresh() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        NahjLiveHost.shared.coordinator.refreshStartRegistration()
        #endif
    }

    /// From launch (a push-to-start or a new token also launches the app in the background).
    static func observe() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        NahjLiveHost.shared.coordinator.start()
        #if DEBUG
        demoIfAsked()
        #endif
        #endif
    }

    #if DEBUG && canImport(ActivityKit)
    /// Screenshots only: `-LiveDemo high|critical|stale` (and `-LiveDemoEnglish`) puts a sample card up. Never in release,
    /// never registered with the server.
    @available(iOS 16.2, *)
    private static func demoIfAsked() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-LiveDemo"), args.indices.contains(i + 1) else { return }
        let kind = args[i + 1], arabic = !args.contains("-LiveDemoEnglish")
        let state = NahjLiveState(pending: 3, since: Date().addingTimeInterval(-2700), risk: kind == "critical" ? 3 : 2,
                                  arabic: arabic, kind: kind == "critical" ? "refund" : "money")
        Task {
            for a in Activity<NahjLiveAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            let stale = Date().addingTimeInterval(kind == "stale" ? 4 : NahjLiveRules.staleAfter)
            _ = try? Activity.request(attributes: NahjLiveAttributes(), content: ActivityContent(state: state, staleDate: stale))
        }
    }
    #endif
}

#if canImport(ActivityKit)
@available(iOS 16.2, *)
@MainActor
final class NahjLiveHost: LiveHost {
    static let shared = NahjLiveHost()
    /// There is one card: everything that waits for this person.
    private static let key = "approvals"
    private static let dismissedKey = "nahj.live.dismissedAt"
    private static let deviceKey = "nahj.live.device"

    private(set) lazy var coordinator = LiveCoordinator(
        host: self,
        paths: LivePaths(register: "/api/push/live-activity", unregister: "/api/live/unregister",
                         registerStart: "/api/push/live-start-token", removeStart: "/api/live/start-token/remove",
                         prefix: "nahj.live"),
        transport: LiveTransport(baseURL: NahjConfig.baseURL, send: NahjLiveHost.send))

    func sync(_ state: NahjLiveState?, newest: Date?) {
        coordinator.refreshStartRegistration()
        guard let state, coordinator.enabled else { endCards(); return }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(NahjLiveRules.staleAfter),
                                      relevanceScore: Double(state.risk * 25 + 25))
        let plan = LiveReconcile.plan(coordinator.cards(), desired: Self.key)
        for id in plan.forget { coordinator.unregister(id) }
        for id in plan.end { coordinator.end(coordinator.activity(id)) }
        let dismissedAt = UserDefaults.standard.object(forKey: Self.dismissedKey) as? Date
        if let current = coordinator.activity(plan.keep) {
            coordinator.update(current, content: content)
        } else if !NahjLiveRules.staysHidden(newest: newest, dismissedAt: dismissedAt) {
            UserDefaults.standard.removeObject(forKey: Self.dismissedKey)
            coordinator.request(NahjLiveAttributes(), content: content)
        }
    }

    func endCards() {
        for card in coordinator.cards() { coordinator.end(coordinator.activity(card.id)) }
    }

    // MARK: LiveHost

    func liveKey(_ attributes: NahjLiveAttributes) -> String { Self.key }

    func registration(_ activity: Activity<NahjLiveAttributes>, token: String) -> [String: String]? {
        body(token: token, arabic: activity.content.state.arabic).map { $0.merging(["activityId": activity.id]) { a, _ in a } }
    }

    func startRegistration(token: String) -> [String: String]? {
        // Roles that decide nothing get no card; in a background launch the role is not known yet and the server decides.
        if let role = NahjNative.shared.role, !["admin", "owner", "manager"].contains(role) { return nil }
        guard NahjShared.readFocus().showApprovals else { return nil }
        return body(token: token, arabic: NahjNative.shared.arabic)
    }

    func dismissedByPerson(key: String) {
        UserDefaults.standard.set(Date(), forKey: Self.dismissedKey)
    }

    private func body(token: String, arabic: Bool) -> [String: String]? {
        guard NahjNative.shared.account != nil, !NahjNative.shared.demo else { return nil }
        return ["token": token, "arabic": arabic ? "true" : "false", "deviceId": Self.deviceID]
    }

    /// A random id for this install, so the server does not start a second card on a device that already has one.
    private static var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: deviceKey) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceKey)
        return id
    }

    // MARK: Requests without a page

    /// A token can arrive while no page is loaded (the server started the card and iOS woke the app), so these requests
    /// do not travel through the web view. They carry the web view's own session cookie and CSRF token to the app's own
    /// server, read at that moment and stored nowhere else.
    private static let send: @Sendable (URLRequest) async -> Int? = { request in
        var request = request
        request.httpShouldHandleCookies = false
        for (field, value) in await NahjLiveHost.sessionHeaders(host: request.url?.host ?? "") { request.setValue(value, forHTTPHeaderField: field) }
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }

    private static func sessionHeaders(host: String) async -> [String: String] {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter {
            let domain = $0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain
            return host == domain || host.hasSuffix("." + domain)
        }
        guard !cookies.isEmpty else { return [:] }
        var headers = HTTPCookie.requestHeaderFields(with: cookies)
        if let csrf = cookies.first(where: { $0.name == "nahj_csrf" })?.value {
            headers["x-csrf-token"] = csrf.removingPercentEncoding ?? csrf
        }
        return headers
    }
}
#endif
