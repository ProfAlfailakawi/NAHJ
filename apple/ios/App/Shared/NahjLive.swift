import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

// MARK: - Live Activity: approvals waiting for the person
//
// Shared by the app and the widget extension (one file, two targets). It exists only while at least one real approval
// request waits for this person: the app starts it, or the server does for a new high-risk one (iOS 17.2+), and the
// server keeps it true (server/liveApprovals.ts). No App Group. It carries a count, the age of the oldest request, the
// highest risk level with its general kind, an opaque id and a language flag: never a case title, a contact's name, an
// amount or an action's wording. Foundation only, so the unit tests run it. What it does: apple/LIVE_ACTIVITY.md.

struct NahjLiveState: Codable, Hashable, Sendable {
    /// How many approval requests wait for this person.
    var pending: Int
    /// When the oldest one was asked (nil when the server's time could not be read: then no timer is shown).
    var since: Date?
    /// The highest risk among them: 0 low, 1 medium, 2 high, 3 critical.
    var risk: Int
    var arabic: Bool
    /// The general kind of the highest-risk one, from a closed list (NahjLiveRules.kind): never the action's own name.
    var kind: String? = nil
    /// That request's opaque id: «راجِع الآن» opens its sheet. It says nothing about the request.
    var top: String? = nil
    // Phase 9, all optional and additive: an older app ignores them and an older server never sends them (`moment == nil` is the
    // approvals card of Phase 1, drawn exactly as before).
    /// Which moment this card is (`NahjMoment.rawValue`). nil: approvals waiting.
    var moment: String? = nil
    /// The moment's own count (skills stopped, tasks escalated, skills ready, requests of mine). Not drawn for «approvals» and «teaching».
    var n: Int? = nil
    /// How many other moments wait behind this one: the chip «و2 غيرها».
    var others: Int? = nil
    /// `waiting`, or a final word: `resumed`, `approved`, `rejected`.
    var stage: String? = nil
}

/// The moments of NAHJ's one card (section 6.9) and their written order. The server holds the same table
/// (server/liveMoments.ts) and the contract file `nahj-live-moments-contract.json` is compared by both.
enum NahjMoment: String, CaseIterable, Sendable {
    case emergency, approvals, escalated, connector, training, request, teaching

    /// 0 ends soonest, 1 needs you, 2 you only follow (the kit's `LivePriorityClass`).
    var cls: Int {
        switch self {
        case .emergency, .approvals, .escalated, .connector: return 1
        case .training, .request, .teaching: return 2
        }
    }
    /// The role's written order inside a class (lower first).
    var rank: Int {
        switch self {
        case .emergency: return 0
        case .approvals: return 1
        case .escalated: return 2
        case .connector: return 3
        case .training: return 0
        case .request: return 1
        case .teaching: return 2
        }
    }
    /// The only moments that may make a sound or an urgent push: a new emergency stop, a request that needs the person, a decision on theirs.
    var decisive: Bool { self == .emergency || self == .approvals || self == .request }
    /// The metrics label (a static word, never an id): the kit refuses anything else.
    var metricKind: String { "nahj." + rawValue }
    /// The emergency stop can be muted but never switched off: a card about a stop that is on must not be silently and permanently stoppable.
    var offable: Bool { self != .emergency }
}

enum NahjLiveRules {
    /// The system marks the activity stale after this long without a refresh from the app.
    static let staleAfter: TimeInterval = 3 * 3600
    /// How long a final card («resumed», a decision on my request) stays after it happened. The server uses the same numbers.
    static let emergencyLinger: TimeInterval = 5 * 60
    static let resultLinger: TimeInterval = 10 * 60
    static func riskRank(_ level: String) -> Int {
        switch level.lowercased() { case "critical": return 3; case "high": return 2; case "medium": return 1; default: return 0 }
    }

    /// Who may decide a request: as the server's decision route does.
    static func canDecide(role: String?, requiredRole: String) -> Bool {
        if role == "admin" || role == "owner" { return true }
        return role == "manager" && requiredRole != "owner" && requiredRole != "admin"
    }

    /// The same closed list as the server's `liveKind` (checked against one contract file).
    static func kind(action: String, reason: String) -> String {
        let text = "\(action) \(reason)".lowercased()
        func has(_ words: [String]) -> Bool { words.contains { text.contains($0) } }
        if has(["refund", "استرداد"]) { return "refund" }
        if has(["invoice", "payment", "price", "discount", "cash", "credit", "فاتور", "دفع", "خصم", "مبلغ", "سعر", "تعويض"]) { return "money" }
        if has(["redact", "patient", "data", "record", "document", "بيانات", "ملف", "وثيق"]) { return "records" }
        if has(["send", "share", "export", "notify", "release", "message", "email", "sms", "إرسال", "رسالة"]) { return "external" }
        return "other"
    }

    /// A card the person swiped away stays away until a request newer than the swipe arrives.
    static func staysHidden(newest: Date?, dismissedAt: Date?) -> Bool {
        guard let dismissedAt else { return false }
        guard let newest else { return true }
        return newest <= dismissedAt
    }
}

/// The card's words. Counts, a risk level and a general kind only.
enum NahjLiveWords {
    static func title(_ n: Int, arabic: Bool) -> String { arabic ? "بانتظارك أنت: \(n)" : "Waiting for you: \(n)" }
    static func staleTitle(arabic: Bool) -> String { arabic ? "اعتمادات تنتظرك" : "Approvals waiting" }
    static func stale(arabic: Bool) -> String { arabic ? "قراءة قديمة — افتح نهج للتحديث" : "Old reading — open NAHJ to refresh" }
    static func review(arabic: Bool) -> String { arabic ? "راجِع الآن" : "Review now" }
    static func oldest(arabic: Bool) -> String { arabic ? "أقدم طلب" : "Oldest" }
    static func risk(_ r: Int, arabic: Bool) -> String {
        switch r {
        case 3: return arabic ? "خطورة حرجة" : "Critical risk"
        case 2: return arabic ? "خطورة عالية" : "High risk"
        case 1: return arabic ? "خطورة متوسطة" : "Medium risk"
        default: return arabic ? "خطورة منخفضة" : "Low risk"
        }
    }
    static func kind(_ kind: String?, arabic: Bool) -> String? {
        switch kind {
        case "refund": return arabic ? "استرداد مالي" : "Refund"
        case "money": return arabic ? "إجراء مالي" : "Financial action"
        case "records": return arabic ? "بيانات وملفات" : "Records"
        case "external": return arabic ? "إرسال خارجي" : "Outbound message"
        case "other": return arabic ? "إجراء تشغيلي" : "Operation"
        default: return nil
        }
    }
}

/// The Mac menu bar's words for the same reading: a count and the highest risk, never a case or an action.
enum NahjLiveMenu {
    static func label(_ state: NahjLiveState?) -> String? {
        guard let n = state?.pending, n > 0 else { return nil }
        return n > 99 ? "99+" : String(n)
    }

    static func headline(_ state: NahjLiveState?, arabic: Bool) -> String {
        let n = state?.pending ?? 0
        if arabic { return n == 0 ? "لا طلب اعتماد ينتظرك" : n == 1 ? "طلب اعتماد واحد ينتظرك" : n == 2 ? "طلبا اعتماد ينتظرانك" : "\(n) طلبات اعتماد تنتظرك" }
        return n == 0 ? "No approval is waiting" : n == 1 ? "1 approval is waiting" : "\(n) approvals are waiting"
    }

    static func risk(_ rank: Int, arabic: Bool) -> String {
        switch rank {
        case 3: return arabic ? "أعلاها حرج" : "Highest: critical"
        case 2: return arabic ? "أعلاها عالي الخطورة" : "Highest: high"
        case 1: return arabic ? "أعلاها متوسط" : "Highest: medium"
        default: return arabic ? "خطورة منخفضة" : "Low risk"
        }
    }
}

#if canImport(AppIntents) && os(iOS)
import AppIntents

/// Set by the app at launch: the intents below run in the app (foreground) and hand the destination over.
enum NahjIntentRouter {
    @MainActor static var reviewNext: (() -> Void)?
    /// «إخفاء» on the card: the app hides the moment on screen. Set at launch; the widget extension never sets it (its copy does nothing).
    @MainActor static var hideCard: (@MainActor () async -> Void)?
}

/// «إخفاء» on the Lock Screen card and the island. A LiveActivityIntent runs in the app's process (the system starts it in the
/// background if needed), so it can end the card, remember this moment as hidden and tell the server. It changes nothing about
/// any request, task, skill or emergency stop.
@available(iOS 17.0, *)
struct HideNahjLiveIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "إخفاء البطاقة"
    static var description = IntentDescription("تخفي بطاقة نهج الحالية من شاشة القفل والجزيرة التفاعلية. لا تغيّر أي طلب ولا مهمة.")
    static var isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        let hide = await MainActor.run { NahjIntentRouter.hideCard }
        await hide?()
        return .result()
    }
}

/// Control Center / Lock Screen / Action button: open the most urgent approval request (its sheet only; the decision
/// is made there, never from the control).
@available(iOS 18.0, *)
struct OpenNahjApprovalsIntent: AppIntent {
    static let title: LocalizedStringResource = "طلبات الاعتماد"
    static let description: IntentDescription? = IntentDescription("يفتح أهم طلب اعتماد ينتظرك في نهج، أو «اليوم» إن لم ينتظر شيء.")
    static let isDiscoverable = false
    @available(iOS, introduced: 18.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run { NahjIntentRouter.reviewNext?() }
        return .result()
    }
}
#endif

#if canImport(ActivityKit) && os(iOS)
@available(iOS 16.1, *)
struct NahjLiveAttributes: ActivityAttributes {
    typealias ContentState = NahjLiveState
}
#endif
