import Foundation

// MARK: - The Apple Watch: what the iPhone tells it
//
// What crosses (a `WatchSnapshot`, built by `NahjWristBuilder` in apple/watch/Shared):
//   • for the person who decides (admin, owner, manager): the requests that wait for them on «اليوم» (the same list as the
//     Lock Screen card and the widgets), each reduced to its general kind from the closed list, its risk level and when it was
//     asked; never one they raised themselves; and from the live moments the app already reads, whether the emergency stop
//     is on, how many skills it stopped and how many tasks are escalated;
//   • for an employee (operator): the stage of their own latest request and the progress percent of its case;
//   • for anyone else, or a demonstration: nothing but the role's «nothing here».
// Never: an account, a cookie, a token, a case title, a contact, the action's own wording, an amount, who asked.
// Only a reading the server has just answered is sent as new (an offline copy keeps the older reading and its time).
// How it crosses is the kit's `WatchKitPhoneLink` (application context, complication transfer, answer to the watch's request).
// The watch makes no network calls. See apple/watch/README.md.

@MainActor
final class NahjWatchLink {
    static let shared = NahjWatchLink()
    static let handoffType = WatchHandoff.activityType(bundleID: "com.dralfailakawi.nahj")
    /// The screens the watch may ask the iPhone to open: a section, never a record.
    static let routes: Set<String> = ["today", "work"]

    private static let readingKey = "nahj.watch.reading"
    private static let forgottenKey = "nahj.watch.forgotten"

    /// What the last fresh reading held, for this account only (kinds, levels, times and counts: nothing else).
    private struct Stored: Codable {
        struct Row: Codable { var k: String; var r: Int; var t: Date?; var s: String; var m: Bool; var d: Bool; var w: String }
        var account: String
        var role: String
        var demo: Bool
        var readAt: Date
        var rows: [Row]
        var progress: [String: Int]
        var emergencyOn = false
        var emergencySince: Date?
        var skillsStopped = 0
        var escalated = 0
        var momentsRead = false
    }

    private init() {
        WatchKitPhoneLink.shared.source = { [unowned self] now in self.snapshot(at: now) }
    }

    /// At launch, before anything else: the app may have been started in the background only to answer the watch.
    func activate() { WatchKitPhoneLink.shared.activate() }

    private var stored: Stored? {
        get { UserDefaults.standard.data(forKey: Self.readingKey).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: Self.readingKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.readingKey) }
        }
    }

    // MARK: What the app tells it

    /// «اليوم» has just been answered by the server (not an offline copy).
    func today(_ bundle: NTodayBundle) {
        let native = NahjNative.shared
        guard let account = native.account, !account.isEmpty else { return }
        let role = native.role
        // Only the cases that a request of this person points to: their progress, nothing else of them.
        let mineCases = Set(bundle.approvals.filter { $0.requestedBy == account }.map(\.workItemId))
        var progress: [String: Int] = [:]
        for w in bundle.work where mineCases.contains(w.id) { progress[w.id] = w.progressPercent }
        // Only what may matter on the wrist: the requests still pending, and the person's own (for their stage).
        let rows = bundle.approvals.compactMap { a -> Stored.Row? in
            let mine = a.requestedBy != nil && a.requestedBy == account
            guard mine || a.status.lowercased() == "pending" else { return nil }
            return Stored.Row(k: NahjLiveRules.kind(action: a.actionName, reason: a.reasonCode), r: NahjLiveRules.riskRank(a.riskLevel),
                              t: NahjLiveBuild.parse(a.requestedAt), s: a.status, m: mine,
                              d: NahjLiveRules.canDecide(role: role, requiredRole: a.requiredRole), w: mine ? a.workItemId : "")
        }
        var next = Stored(account: account, role: role ?? "", demo: native.demo, readAt: Date(), rows: rows, progress: progress)
        // The moments already read for this account stay until the next answer replaces them.
        if let old = stored, old.account == account, old.momentsRead {
            next.emergencyOn = old.emergencyOn; next.emergencySince = old.emergencySince
            next.skillsStopped = old.skillsStopped; next.escalated = old.escalated; next.momentsRead = true
        }
        stored = next
        UserDefaults.standard.removeObject(forKey: Self.forgottenKey)
        WatchKitPhoneLink.shared.schedulePush()
    }

    /// The server's live moments (`/api/push/live-moments`), as the Lock Screen card reads them.
    func moments(_ list: [NahjLiveMoment]) {
        guard let account = NahjNative.shared.account, var s = stored, s.account == account else { return }
        let stop = list.first { $0.kind == .emergency && !$0.isFinal }
        s.emergencyOn = stop != nil
        s.emergencySince = stop?.state.since
        s.skillsStopped = stop?.state.n ?? 0
        s.escalated = list.first { $0.kind == .escalated }?.state.n ?? 0
        s.momentsRead = true
        stored = s
        WatchKitPhoneLink.shared.schedulePush()
    }

    /// Signed out, or another account: nothing of the last person stays on the watch either.
    func signedOut() {
        stored = nil
        UserDefaults.standard.set(true, forKey: Self.forgottenKey)
        WatchKitPhoneLink.shared.schedulePush()
    }

    // MARK: Building the snapshot

    private var zone: TimeZone { .current }

    func snapshot(at now: Date) -> WatchSnapshot? {
        let forgotten = UserDefaults.standard.bool(forKey: Self.forgottenKey)
        guard let account = NahjNative.shared.account, let s = stored, s.account == account else {
            return WatchSnapshot.outgoing(reading: nil, forgotten: forgotten, at: now, zone: zone)
        }
        let approvals = s.rows.map {
            NahjWristApproval(kind: $0.k, risk: $0.r, askedAt: $0.t, status: $0.s, mine: $0.m, decidable: $0.d, workItemID: $0.w)
        }
        let moments = s.momentsRead
            ? NahjWristMoments(emergencyOn: s.emergencyOn, emergencySince: s.emergencySince, skillsStopped: s.skillsStopped, escalated: s.escalated)
            : nil
        let input = NahjWristInputBuild.input(role: s.role, demo: s.demo, approvals: approvals, progress: s.progress, moments: moments, now: now)
        let reading = NahjWristBuilder.snapshot(input, readAt: min(s.readAt, now), now: now, zone: zone)
        return WatchSnapshot.outgoing(reading: reading, forgotten: false, at: now, zone: zone)
    }

    // MARK: «افتح على الآيفون»

    /// The watch's handoff: a section name (`today`, `work`), never a record. Anything else is ignored.
    static func open(activity: NSUserActivity) -> Bool {
        guard activity.activityType == handoffType else { return false }
        let route = (activity.userInfo?[WatchHandoff.routeKey] as? String) ?? ""
        guard routes.contains(route) else { return true }
        _ = NahjCompanion.shared.handle(url: NahjLink.url(route))
        return true
    }
}
