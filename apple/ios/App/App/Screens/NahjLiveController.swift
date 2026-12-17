import Foundation
import UIKit
#if canImport(ActivityKit)
import ActivityKit
import WebKit
#endif

/// NAHJ's Live Activity: ONE card per person, chosen by the calm engine (NahjLiveCalm.swift) among the person's moments (section
/// 6.9): approvals waiting, the emergency stop, escalated tasks, a connector in trouble, skills ready to promote, a request of
/// theirs, a teaching session. The approvals card of the first release is the first of them and looks as it did. Starting,
/// updating, ending, orphan cleanup, push tokens and retries are LiveActivityKit's. The server keeps the card true with the
/// card's push token and starts it itself (iOS 17.2+) for a moment that needs the person; the app, when open, reads the same
/// list (`/api/push/live-moments`) and falls back to what its own screen holds when it cannot. No audio, no speech.
/// What it shows and when: apple/LIVE_ACTIVITY.md.
///
/// The person's memory (what they hid, what they switched off, the quiet hours, the counters) is the kit's `LiveCalmStore`:
/// small JSON in UserDefaults, on this phone only.
@MainActor
enum NahjLive {
    private enum Key {
        static let lastEvent = "nahj.liveCalm.lastEvent"
        static let pendingStop = "nahj.liveCalm.pendingStop"
        static let device = "nahj.live.device"
        static let dismissedAt = "nahj.live.dismissedAt"
    }
    private static var defaults: UserDefaults { .standard }
    static let calm = LiveCalmStore(prefix: "nahj.liveCalm")

    static var hideMemory: LiveHideMemory {
        get { calm.load("hide", default: LiveHideMemory()) }
        set { calm.save(newValue, "hide") }
    }
    static var calmSettings: LiveCalmSettings {
        get { calm.load("settings", default: LiveCalmSettings()) }
        set { calm.save(newValue, "settings") }
    }
    static var metrics: LiveMetrics {
        get { calm.load("metrics", default: LiveMetrics()) }
        set { calm.save(newValue, "metrics") }
    }
    static var permission: LivePermissionState {
        get { calm.load("permission", default: LivePermissionState()) }
        set { calm.save(newValue, "permission") }
    }
    // MARK: The «شاشة القفل» page

    static var screenSettings: LiveCalmSettings {
        NahjLiveCalm.screenSettings(calmSettings, allowed: mayStartCards, role: NahjNative.shared.role)
    }

    /// True while a card of the app is on the Lock Screen / Dynamic Island.
    static var running: Bool {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return false }
        return NahjLiveHost.shared.coordinator.cards().contains { $0.phase.isLive }
        #else
        return false
        #endif
    }

    /// Saved, then carried to the card on screen and to the server. The main switch is also the answer to the one question.
    static func applyScreen(_ edited: LiveCalmSettings) {
        let shown = screenSettings
        guard edited != shown else { return }
        let next = NahjLiveCalm.storing(edited, shown: shown, role: NahjNative.shared.role)
        // A kind turned back on also loses an old «stopped» mark, so nothing stays off behind the person's back.
        var h = hideMemory
        for m in NahjMoment.allCases where m.offable && !next.disabledCards.contains(m.metricKind) { h.resume(kind: m.metricKind) }
        hideMemory = h
        calmSettings = next
        if next.allOff != shown.allOff {
            var s = permission
            s.recordAnswer(yes: !next.allOff)
            permission = s
        }
        if next.allOff { switchedOff() } else { settingsChanged() }
    }

    /// Off: every card ends and the server stops starting them on this phone.
    private static func switchedOff() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        refreshTask?.cancel()
        NahjLiveHost.shared.coordinator.endAll()
        NahjLiveHost.shared.coordinator.removeStartRegistration()
        #endif
    }

    private static func count(_ event: LiveMetrics.Event, kind: String) {
        var m = metrics
        m.record(event, kind: kind, allowed: NahjLiveCalm.metricKinds)
        metrics = m
    }

    /// A phone that already ran the first release (it has a device id or another `nahj.live.` value: a start token, a swipe) is a
    /// yes it gave by using the feature: it keeps its cards and is never asked. Only a fresh install is asked, at the first
    /// decisive moment, once. Nothing here mints an id.
    static var permissionStatus: LivePermissionStatus {
        // Only the keys a registration, a card or a swipe wrote count: the system's start token is stored at every launch, even before sign-in.
        NahjLiveCalm.permissionStatus(answeredYes: permission.answeredYes, hadFirstRelease: NahjLiveCalm.hadFirstRelease(keys: defaults.dictionaryRepresentation().keys))
    }
    static var mayStartCards: Bool { permissionStatus == .allowed }

    // MARK: What the last reading said

    private static var localMoment: NahjLiveMoment?
    private static var serverMoments: [NahjLiveMoment]?
    private static var fetchedAt: Date?
    /// When the screen last gave its reading and when the server last answered: the newer one wins for the approvals moment.
    private static var localAt = Date.distantPast
    private static var serverAt = Date.distantPast
    private static var fetching = false
    private static var refreshTask: Task<Void, Never>?

    /// The words follow the person's own language setting in the app.
    private static var arabic: Bool { NahjNative.shared.arabic }

    /// A new reading from «اليوم». `newest` is when the latest of those requests was asked.
    static func sync(_ state: NahjLiveState?, newest: Date? = nil) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        guard !NahjNative.shared.demo else { localMoment = nil; serverMoments = nil; NahjLiveHost.shared.endCards(); return }
        let before = localMoment?.state.pending
        localMoment = NahjLiveCalm.approvalsMoment(state, newest: newest)
        localAt = Date()
        newestAsked = newest
        // A changed count (a request just decided here) is news the server's answer, up to a minute old, does not have: ask again now.
        if localMoment?.state.pending != before { fetchedAt = nil }
        fetchMoments()
        apply()
        #endif
    }
    private static var newestAsked: Date?

    /// Nothing waits any more: nothing stays on the Lock Screen. The server may still start one for a new request.
    static func end() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        localMoment = nil
        NahjLiveHost.shared.endCards()
        #endif
    }

    /// Signed out, another account, or a Focus that hides approvals: the cards go and the server starts no more here.
    static func stop() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        localMoment = nil; serverMoments = nil; refreshTask?.cancel()
        NahjLiveHost.shared.coordinator.endAll()
        NahjLiveHost.shared.coordinator.removeStartRegistration()
        #endif
    }

    /// Who is signed in, their role or language changed.
    static func refresh() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        serverMoments = nil; fetchedAt = nil
        NahjLiveHost.shared.coordinator.refreshStartRegistration()
        #endif
    }

    /// From launch (a push-to-start or a new token also launches the app in the background).
    static func observe() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        NahjIntentRouter.hideCard = { await NahjLive.hide() }
        NahjLiveHost.shared.coordinator.start()
        // Switched off stays off: a card the server started before it heard, and the start registration, go at launch.
        if calmSettings.allOff { switchedOff() }
        #if DEBUG
        demoIfAsked()
        #endif
        #endif
    }

    #if canImport(ActivityKit)
    /// The server's list of this person's moments, at most once a minute; offline it stays what it was and the local reading holds.
    @available(iOS 16.2, *)
    private static func fetchMoments() {
        guard !fetching, NahjNative.shared.account != nil else { return }
        if let at = fetchedAt, Date().timeIntervalSince(at) < 60 { return }
        fetching = true
        Task { @MainActor in
            defer { fetching = false }
            let data = await NahjLiveHost.get("/api/push/live-moments?ar=\(arabic ? "1" : "0")")
            fetchedAt = Date()
            guard let data, let moments = NahjLiveCalm.decode(data) else { return }
            serverMoments = moments
            serverAt = Date()
            NahjWatchLink.shared.moments(moments)
            apply()
        }
    }

    /// The current set of moments: the server's when it could be read, else the approvals the screen holds.
    private static var moments: [NahjLiveMoment] {
        NahjLiveCalm.merge(server: serverMoments, local: localMoment, localIsNewer: localAt > serverAt)
    }

    @available(iOS 16.2, *)
    private static func apply(now: Date = Date()) {
        let host = NahjLiveHost.shared
        let kit = host.coordinator
        host.refreshStart()
        guard kit.enabled else { host.endCards(); return }
        var hide = hideMemory
        hide.prune(now: now)
        askToStopIfPending()
        let dismissedAt = defaults.object(forKey: Key.dismissedAt) as? Date
        let picked = NahjLiveCalm.pick(moments, hide: hide, settings: calmSettings) { m in
            // A card swiped away stays away until a newer request, as in the first release.
            m.kind != .approvals || !NahjLiveRules.staysHidden(newest: newestAsked, dismissedAt: dismissedAt)
        }
        guard let primary = picked.primary, var state = NahjLiveCalm.shown(picked) else { host.endCards(); scheduleRefresh(active: false); return }
        state.moment = primary.kind.rawValue
        let plan = LiveReconcile.plan(kit.cards(), desired: NahjLiveHost.key)
        for id in plan.forget { kit.unregister(id) }
        for id in plan.end { kit.end(kit.activity(id)) }
        let current = kit.activity(plan.keep)

        if primary.isFinal {
            // A result is told on a card that is already there, then it leaves by itself: the app never starts a card to end it.
            if let current {
                let linger = primary.kind == .emergency ? NahjLiveRules.emergencyLinger : NahjLiveRules.resultLinger
                kit.end(current, final: state, linger: linger)
            }
            scheduleRefresh(active: false)
            return
        }
        // Rule 8: the one question, at the first decisive moment that deserves it, never at launch.
        if permissionStatus == .notDetermined {
            if permission.decide(worthyEvent: NahjLiveCalm.worthyEvent(picked), status: .notDetermined) == .ask { askPermission() }
        }
        guard mayStartCards else { scheduleRefresh(active: current != nil); return }
        UserDefaults.standard.set(primary.kind.rawValue + "\u{1F}" + primary.eventKey, forKey: Key.lastEvent)
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(NahjLiveRules.staleAfter), relevanceScore: NahjLiveCalm.relevance(state))
        if let current {
            if current.content.state != state { kit.update(current, content: content) }
        } else {
            defaults.removeObject(forKey: Key.dismissedAt)
            kit.request(NahjLiveAttributes(), content: content)
            count(.shown, kind: primary.kind.metricKind)
        }
        scheduleRefresh(active: true)
    }

    /// While a card is up the app looks again every ten minutes it stays open (a clock is the system's; a count is the server's).
    @available(iOS 16.2, *)
    private static func scheduleRefresh(active: Bool) {
        refreshTask?.cancel()
        guard active else { return }
        refreshTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            fetchedAt = nil
            fetchMoments()
            apply()
        }
    }
    #endif

    // MARK: Questions (in the app, never on the Lock Screen)

    /// True only when the alert was really put on screen (there is a foreground scene and a key window).
    @discardableResult
    private static func present(title: String, yes: String, no: String, onAnswer: @escaping (Bool) -> Void) -> Bool {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              var top = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: no, style: .cancel) { _ in onAnswer(false) })
        alert.addAction(UIAlertAction(title: yes, style: .default) { _ in onAnswer(true) })
        top.present(alert, animated: true)
        return true
    }

    private static func askPermission() {
        guard permission.askedAt == nil else { return }
        let q = LivePermissionCopy.question(english: !arabic)
        let shown = present(title: q.text, yes: q.yes, no: q.notNow) { yes in
            var s = permission
            s.recordAnswer(yes: yes)
            permission = s
            #if canImport(ActivityKit)
            if yes, #available(iOS 16.2, *) { apply(); NahjLiveHost.shared.refreshStart() }
            #endif
        }
        permission = NahjLiveCalm.recordingAsked(permission, shown: shown, now: Date())
    }

    /// The third time a kind is hidden, one question: stop this kind? Asked when the app is next in front.
    private static func askToStopIfPending() {
        guard let raw = defaults.string(forKey: Key.pendingStop), let moment = NahjMoment.allCases.first(where: { $0.metricKind == raw }) else { return }
        defaults.removeObject(forKey: Key.pendingStop)
        guard moment.offable else { return }
        let word = NahjLiveFace.Words.title(moment, arabic: arabic)
        let title = arabic ? "إيقاف بطاقات «\(word)»؟" : "Stop showing “\(word)” cards?"
        present(title: title, yes: arabic ? "إيقاف" : "Stop", no: arabic ? "إبقاء" : "Keep") { stop in
            let (s, h) = NahjLiveCalm.applyStop(moment, stop: stop, settings: calmSettings, hide: hideMemory)
            calmSettings = s
            hideMemory = h
            if stop { settingsChanged() }
        }
    }

    // MARK: Hide

    /// The card's «إخفاء»: ends this moment's card on this device, unregisters its token and remembers THIS moment as hidden (a new
    /// event of the same kind shows again). It changes nothing about any request, task, skill or emergency stop. The app may be
    /// running only for this, so it waits for the server.
    static func hide() async {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = NahjLiveHost.shared.coordinator
        var waits: [Task<Void, Never>] = []
        for card in kit.activities where card.activityState == .active || card.activityState == .stale {
            remember(hidden: lastEvent(for: card.content.state))
            if let wait = kit.end(card) { waits.append(wait) }
        }
        for wait in waits { await wait.value }
        kit.refreshStartRegistration()
        #endif
    }

    /// The person swiped the card away: the same as «إخفاء», without touching the card.
    fileprivate static func swiped() {
        remember(hidden: lastEvent(for: nil))
        defaults.set(Date(), forKey: Key.dismissedAt)
    }

    /// Which event the card on screen stands for: the one the app last put there (kept across launches, since the intent can run
    /// in a launch of its own), else the server's list for the card's own moment.
    private static func lastEvent(for state: NahjLiveState?) -> (kind: NahjMoment, key: String)? {
        if let state, let m = NahjMoment(rawValue: state.moment ?? "approvals"), let hit = moments.first(where: { $0.kind == m }) { return (m, hit.eventKey) }
        guard let raw = defaults.string(forKey: Key.lastEvent) else { return nil }
        let parts = raw.components(separatedBy: "\u{1F}")
        guard parts.count == 2, let kind = NahjMoment(rawValue: parts[0]) else { return nil }
        return (kind, parts[1])
    }

    private static func remember(hidden event: (kind: NahjMoment, key: String)?) {
        guard let event else { return }
        var h = hideMemory
        let outcome = h.hide(eventKey: event.key, kind: event.kind.metricKind, now: Date())
        hideMemory = h
        if outcome != .alreadyHidden { count(.hidden, kind: event.kind.metricKind) }
        if case .askToStop = outcome, event.kind.offable { defaults.set(event.kind.metricKind, forKey: Key.pendingStop) }
    }

    /// The moments this phone has dealt with (up to eight, newest first): the server does not start them again.
    static var calmFields: [String: String] { NahjLiveCalm.serverFields(settings: calmSettings, hide: hideMemory) }

    /// The cards page (or the «stop» answer) changed what the person wants: the server hears it with the next registration (sent now),
    /// and the card follows it.
    static func settingsChanged() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = NahjLiveHost.shared.coordinator
        apply()
        // A card that stays keeps its state, but its registration body now carries the new fields.
        for card in kit.activities where card.activityState == .active || card.activityState == .stale { kit.update(card, content: card.content) }
        kit.refreshStartRegistration()
        #endif
    }

    /// Signed out or another account: what the last person hid, asked and counted belongs to them.
    static func forget() {
        localMoment = nil; serverMoments = nil; fetchedAt = nil; refreshTask?.cancel()
        for name in ["hide", "permission", "metrics"] { calm.remove(name) }
        for key in [Key.lastEvent, Key.pendingStop] { defaults.removeObject(forKey: key) }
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
    static let key = "approvals"
    private static let deviceKey = "nahj.live.device"

    private(set) lazy var coordinator = LiveCoordinator(
        host: self,
        paths: LivePaths(register: "/api/push/live-activity", unregister: "/api/live/unregister",
                         registerStart: "/api/push/live-start-token", removeStart: "/api/live/start-token/remove",
                         prefix: "nahj.live"),
        transport: LiveTransport(baseURL: NahjConfig.baseURL, send: NahjLiveHost.send))

    func refreshStart() { coordinator.refreshStartRegistration() }

    func endCards() {
        for card in coordinator.cards() { coordinator.end(coordinator.activity(card.id)) }
    }

    // MARK: LiveHost

    func liveKey(_ attributes: NahjLiveAttributes) -> String { Self.key }

    func registration(_ activity: Activity<NahjLiveAttributes>, token: String) -> [String: String]? {
        // The sound's rules and what the person hid ride along, so the server keeps the same silence and the same memory.
        guard !NahjLive.calmSettings.allOff else { return nil }
        return body(token: token, arabic: activity.content.state.arabic).map { $0.merging(["activityId": activity.id]) { a, _ in a } }
            .map { $0.merging(NahjLive.calmFields) { a, _ in a } }
    }

    func startRegistration(token: String) -> [String: String]? {
        // Roles that decide nothing get no card; in a background launch the role is not known yet and the server decides.
        if let role = NahjNative.shared.role, !["admin", "owner", "manager", "operator"].contains(role) { return nil }
        guard NahjShared.readFocus().showApprovals else { return nil }
        // The server starts a card only for a person who said yes (or whose phone already ran the first release).
        guard NahjLive.mayStartCards, !NahjLive.calmSettings.allOff else { return nil }
        return body(token: token, arabic: NahjNative.shared.arabic).map { $0.merging(NahjLive.calmFields) { a, _ in a } }
    }

    func dismissedByPerson(key: String) {
        NahjLive.swiped()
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

    /// A read of the app's own server with the web view's session (`nil` when it cannot be read: offline, signed out, a failure).
    static func get(_ path: String) async -> Data? {
        guard let url = URL(string: path, relativeTo: NahjConfig.baseURL)?.absoluteURL else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        for (field, value) in await sessionHeaders(host: url.host ?? "") { request.setValue(value, forHTTPHeaderField: field) }
        guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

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
