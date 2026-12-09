import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

// MARK: - Live Activity: approvals waiting for the person
//
// Shared by the app and the widget extension (one file, two targets). Started by the app, only while at least one
// approval request is really waiting for this person; the server then keeps it true with the card's own push token
// (each new request and each decision, server/nativePush.ts), and ends it when none waits. No App Group. It
// carries a count, the age of the oldest request, the highest risk level and a language flag: never a case title, a
// contact's name or an action's wording. Foundation only, so the unit tests run the state.

struct NahjLiveState: Codable, Hashable {
    /// How many approval requests wait for this person.
    var pending: Int
    /// When the oldest one was asked (nil when the server's time could not be read: then no timer is shown).
    var since: Date?
    /// The highest risk among them: 0 low, 1 medium, 2 high, 3 critical.
    var risk: Int
    var arabic: Bool
}

enum NahjLiveRules {
    /// The system marks the activity stale after this long without a refresh from the app.
    static let staleAfter: TimeInterval = 3 * 3600
    static func riskRank(_ level: String) -> Int {
        switch level.lowercased() { case "critical": return 3; case "high": return 2; case "medium": return 1; default: return 0 }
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

    static func hex(_ token: Data) -> String { token.map { String(format: "%02x", $0) }.joined() }

    /// What the app tells the server about one card (POST /api/push/live-activity). A token and a language flag only.
    static func tokenBody(token: String, arabic: Bool, end: Bool) -> [String: Any] {
        end ? ["token": token, "end": true] : ["token": token, "arabic": arabic]
    }
}

#if canImport(AppIntents) && os(iOS)
import AppIntents

/// Set by the app at launch: the intents below run in the app (foreground) and hand the destination over.
enum NahjIntentRouter {
    @MainActor static var reviewNext: (() -> Void)?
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
