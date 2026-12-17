import Foundation

// MARK: - What leaves the app's own screens: the widget's reading, Spotlight entries, Handoff and notification buttons
//
// Pure Foundation (the unit tests in apple/NativeTests run this very file). Everything here is built from what the
// person's own native screens already loaded; no name of a customer or a person is ever written to the widget.

// MARK: Widget reading

enum NahjBriefingBuild {
    /// Latin digits everywhere (the page prints them the same way).
    private static func n(_ v: Int) -> String { String(v) }

    static func requests(_ count: Int, arabic: Bool) -> String {
        if arabic {
            switch count {
            case 1: return "طلب واحد ينتظرك"
            case 2: return "طلبان ينتظرانك"
            case 3...10: return "\(n(count)) طلبات تنتظرك"
            default: return "\(n(count)) طلبًا ينتظرك"
            }
        }
        return count == 1 ? "1 request needs you" : "\(n(count)) requests need you"
    }

    static func inProgress(_ count: Int, arabic: Bool) -> String {
        if arabic {
            switch count {
            case 0: return "لا حالات عمل جارية"
            case 1: return "حالة عمل جارية واحدة"
            case 2: return "حالتا عمل جاريتان"
            case 3...10: return "\(n(count)) حالات عمل جارية"
            default: return "\(n(count)) حالة عمل جارية"
            }
        }
        return count == 0 ? "No cases in progress" : count == 1 ? "1 case in progress" : "\(n(count)) cases in progress"
    }

    /// The reading for the widget, or nil when there is no signed-in person to speak for.
    static func make(bundle: NTodayBundle, account: String?, role: String?, arabic: Bool, now: Date = Date()) -> NahjBriefing? {
        guard let account, !account.isEmpty else { return nil }
        let needs = bundle.needsYou
        let active = bundle.work.filter { $0.state != "completed" && $0.channel != "simulator" }.count
        // The same list as the server's widget reading and the Live Activity: what this person may really decide.
        let waiting = NahjLiveBuild.waiting(bundle: bundle, role: role, account: account)
        let headline = needs > 0 ? requests(needs, arabic: arabic) : (arabic ? "لا شيء ينتظرك الآن" : "Nothing needs you now")
        return NahjBriefing(account: account, role: role ?? "", updatedAt: now, headline: headline,
                            detail: inProgress(active, arabic: arabic),
                            primary: needs, primaryLabel: arabic ? "ينتظرك" : "Needs you",
                            secondary: active, secondaryLabel: arabic ? "عمل جارٍ" : "In progress",
                            destination: needs > 0 ? "today" : "work", arabic: arabic,
                            approvals: approvalRefs(waiting, now: now), waiting: waiting.count,
                            oldest: waiting.compactMap { NahjLiveBuild.parse($0.requestedAt) }.filter { $0 <= now }.min())
    }

    /// The waiting requests for the widget and Shortcuts: most urgent first (risk, then the oldest), eight at most.
    static func approvalRefs(_ pending: [NApproval], now: Date = Date()) -> [NahjApprovalRef] {
        let refs = pending.compactMap { a -> NahjApprovalRef? in
            let id = NahjPath.segment(a.id)
            guard !id.isEmpty else { return nil }
            let asked = NahjLiveBuild.parse(a.requestedAt).flatMap { $0 <= now ? $0 : nil }
            return NahjApprovalRef(id: id, kind: a.actionName.trimmingCharacters(in: .whitespacesAndNewlines),
                                   risk: NahjLiveRules.riskRank(a.riskLevel), requestedAt: asked,
                                   group: NahjLiveRules.kind(action: a.actionName, reason: a.reasonCode))
        }
        return Array(refs.sorted { x, y in
            if x.risk != y.risk { return x.risk > y.risk }
            return (x.requestedAt ?? .distantFuture) < (y.requestedAt ?? .distantFuture)
        }.prefix(8))
    }
}

// MARK: Live Activity (approvals waiting for this person)
//
// Only the count, the age of the oldest request and the highest risk level: no case title, no contact, no action name.

enum NahjLiveBuild {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    static func parse(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : (withFraction.date(from: s) ?? plain.date(from: s))
    }

    /// The requests that really wait for this person: a readable ISO time (never the seed's display text), when the
    /// role is known only what that role may decide, and not an MCP request this person raised unless they are the owner:
    /// exactly where the server's decide route refuses them (`selfBarred` in server/liveApprovals.ts).
    static func waiting(bundle: NTodayBundle, role: String?, account: String? = nil) -> [NApproval] {
        bundle.pendingApprovals.filter {
            parse($0.requestedAt) != nil && $0.channel != "simulator" && (role == nil || NahjLiveRules.canDecide(role: role, requiredRole: $0.requiredRole))
                && !(account != nil && $0.requestedBy == account && $0.channel == "mcp" && role != nil && role != "owner")
        }
    }

    /// The Live Activity to show now, or nil when nothing waits (then any running one ends).
    static func state(bundle: NTodayBundle, arabic: Bool, now: Date = Date(), role: String? = nil, account: String? = nil) -> NahjLiveState? {
        let waiting = waiting(bundle: bundle, role: role, account: account)
        let at: (NApproval) -> Date = { parse($0.requestedAt) ?? .distantFuture }
        // The highest risk, and the oldest among equals: as the server picks it.
        guard let top = waiting.min(by: { a, b in
            let x = NahjLiveRules.riskRank(a.riskLevel), y = NahjLiveRules.riskRank(b.riskLevel)
            return x != y ? x > y : at(a) < at(b)
        }) else { return nil }
        let since = waiting.map(at).filter { $0 <= now }.min()
        let id = NahjPath.segment(top.id)
        return NahjLiveState(pending: waiting.count, since: since, risk: NahjLiveRules.riskRank(top.riskLevel), arabic: arabic,
                             kind: NahjLiveRules.kind(action: top.actionName, reason: top.reasonCode), top: id.isEmpty ? nil : id)
    }

    /// When the latest of them was asked (a card swiped away comes back only for a newer one).
    static func newest(bundle: NTodayBundle, role: String?, account: String? = nil) -> Date? {
        waiting(bundle: bundle, role: role, account: account).compactMap { parse($0.requestedAt) }.max()
    }
}

// MARK: Spotlight (pending approvals and cases in motion: what the person already sees on their own screens)

struct NahjSpotItem: Equatable {
    var uid: String
    var title: String
    var detail: String
    var keywords: [String]
}

struct NahjSpotTarget: Equatable {
    /// The destination of the dock to open.
    var destination: String
    /// An approval request to present once there.
    var approval: String?
}

enum NahjSpot {
    static let prefix = "nahj:"

    static func items(from bundle: NTodayBundle, arabic: Bool) -> [NahjSpotItem] {
        var out: [NahjSpotItem] = []
        for a in bundle.pendingApprovals.prefix(20) {
            let id = NahjPath.segment(a.id)
            guard !id.isEmpty else { continue }
            // No case title and no contact name: Spotlight keeps the kind of request only (a case title can carry a person's name).
            let title = [NLang.pick("اعتماد", "Approval", arabic: arabic), a.actionName].filter { !$0.isEmpty }.joined(separator: ": ")
            out.append(NahjSpotItem(uid: prefix + "approval:" + id, title: "نهج — " + title, detail: "",
                                    keywords: [a.actionName, "نهج", "NAHJ"].filter { !$0.isEmpty }))
        }
        for w in bundle.work.filter({ $0.state != "completed" }).prefix(20) {
            let id = NahjPath.segment(w.id)
            guard !id.isEmpty else { continue }
            // The case's code and service, never the contact's name or the case title.
            out.append(NahjSpotItem(uid: prefix + "work:" + id, title: "نهج — " + [w.code, w.skillName].filter { !$0.isEmpty }.joined(separator: " · "),
                                    detail: "",
                                    keywords: [w.code, w.skillName, "نهج", "NAHJ"].filter { !$0.isEmpty }))
        }
        return out
    }

    /// Where a Spotlight result leads. Only this file's own uids; the id is cleaned like any path segment.
    static func target(forUID uid: String) -> NahjSpotTarget? {
        guard uid.hasPrefix(prefix) else { return nil }
        let rest = uid.dropFirst(prefix.count)
        if rest.hasPrefix("approval:") {
            let id = NahjPath.segment(String(rest.dropFirst("approval:".count)))
            return id.isEmpty ? nil : NahjSpotTarget(destination: "today", approval: id)
        }
        if rest.hasPrefix("work:") {
            let id = NahjPath.segment(String(rest.dropFirst("work:".count)))
            return id.isEmpty ? nil : NahjSpotTarget(destination: "work", approval: nil)
        }
        return nil
    }
}

// MARK: Handoff (the section only)

enum NahjHandoff {
    static let activityType = "com.dralfailakawi.nahj.section"
    /// The page's own address for a section (`/#today`): what another device's browser opens. Letters only, like the page's router.
    static func webURL(for id: String, base: URL) -> URL? {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return URL(string: base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/#" + id)
    }
}

// MARK: Notification buttons (every one opens the app: nothing is decided from a lock screen)

struct NahjNotifyAction: Equatable { var id: String; var title: String }
struct NahjNotifyCategory: Equatable {
    var id: String
    var actions: [NahjNotifyAction]
    /// What a locked iPhone shows instead of the title and body (no business name, no action, no amount).
    var lockedPlaceholder: String
}

enum NahjNotify {
    /// The category the server names in `aps.category` for a new approval request.
    static let approval = "NAHJ_APPROVAL"
    /// Every other push (invoices, autopilot, the notification queue): no buttons, only the locked placeholder.
    static let general = "NAHJ_GENERAL"

    /// Approving or rejecting needs the evidence and, often, a written reason: so no button here decides. They open the request or the day.
    /// While the iPhone is locked (Settings ▸ Notifications ▸ Show Previews: «When Unlocked», the default) the title is hidden too
    /// and only the placeholder shows: the work's title and the action stay off the Lock Screen.
    static func categories(arabic: Bool) -> [NahjNotifyCategory] {
        [
            NahjNotifyCategory(id: approval, actions: [
                NahjNotifyAction(id: "review", title: arabic ? "راجع الطلب" : "Review request"),
                NahjNotifyAction(id: "today", title: arabic ? "افتح اليوم" : "Open Today"),
            ], lockedPlaceholder: arabic ? "طلب اعتماد ينتظر مراجعتك" : "An approval request is waiting for you"),
            NahjNotifyCategory(id: general, actions: [],
                               lockedPlaceholder: arabic ? "تنبيه جديد في نهج" : "New notification in NAHJ"),
        ]
    }
}
