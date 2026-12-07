import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

// MARK: - Live Activity: approvals waiting for the person
//
// Shared by the app and the widget extension (one file, two targets). Started and ended locally by the app (no push
// token, no server, no App Group), only while at least one approval request is really waiting for this person. It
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

#if canImport(ActivityKit) && os(iOS)
@available(iOS 16.1, *)
struct NahjLiveAttributes: ActivityAttributes {
    typealias ContentState = NahjLiveState
}
#endif
