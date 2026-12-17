import Foundation

// MARK: - What the widgets show (a reading of what the person's own screens already show)
//
// Written by the app, read by the widget extension. It holds no token, cookie or password, and no names:
// counts and a short line only (a Lock Screen is a poor place for anything more). Foundation only, so tests run it.

struct NahjBriefing: Codable, Equatable {
    var account: String
    var role: String
    var updatedAt: Date
    /// The one line that matters now, and the quieter line under it (already in the person's language).
    var headline: String
    var detail: String
    /// Up to two numbers with their labels.
    var primary: Int
    var primaryLabel: String
    var secondary: Int
    var secondaryLabel: String
    /// Destination the widget opens (`nahj://open/<id>`).
    var destination: String
    /// The language the lines were written in: the widget lays itself out the same way.
    var arabic: Bool
    /// The approval requests waiting for this person (most urgent first): the server's id, the kind of action, the risk
    /// and when it was asked. Never the case title or a contact. Only ever *opened* from outside the app, never decided.
    var approvals: [NahjApprovalRef]
    /// All that wait and the oldest of them (`approvals` keeps eight at most).
    var waiting: Int? = nil
    var oldest: Date? = nil

    init(account: String, role: String, updatedAt: Date, headline: String, detail: String, primary: Int, primaryLabel: String,
         secondary: Int, secondaryLabel: String, destination: String, arabic: Bool, approvals: [NahjApprovalRef] = [], waiting: Int? = nil, oldest: Date? = nil) {
        self.account = account; self.role = role; self.updatedAt = updatedAt; self.headline = headline; self.detail = detail
        self.primary = primary; self.primaryLabel = primaryLabel; self.secondary = secondary; self.secondaryLabel = secondaryLabel
        self.destination = destination; self.arabic = arabic; self.approvals = approvals
        self.waiting = waiting; self.oldest = oldest
    }

    /// A newer app may add fields and an older widget must still read it: everything has a fallback.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        account = (try? c.decode(String.self, forKey: .account)) ?? ""
        role = (try? c.decode(String.self, forKey: .role)) ?? ""
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 0)
        headline = (try? c.decode(String.self, forKey: .headline)) ?? ""
        detail = (try? c.decode(String.self, forKey: .detail)) ?? ""
        primary = (try? c.decode(Int.self, forKey: .primary)) ?? 0
        primaryLabel = (try? c.decode(String.self, forKey: .primaryLabel)) ?? ""
        secondary = (try? c.decode(Int.self, forKey: .secondary)) ?? 0
        secondaryLabel = (try? c.decode(String.self, forKey: .secondaryLabel)) ?? ""
        destination = (try? c.decode(String.self, forKey: .destination)) ?? ""
        arabic = (try? c.decode(Bool.self, forKey: .arabic)) ?? true
        waiting = try? c.decode(Int.self, forKey: .waiting)
        oldest = try? c.decode(Date.self, forKey: .oldest)
        approvals = (try? c.decode([NahjApprovalRef].self, forKey: .approvals)) ?? []
    }
    enum Keys: String, CodingKey { case account, role, updatedAt, headline, detail, primary, primaryLabel, secondary, secondaryLabel, destination, arabic, approvals, waiting, oldest }
}

/// One approval request as the widgets and Shortcuts know it: enough to recognise it and open its sheet, nothing more.
struct NahjApprovalRef: Codable, Equatable, Hashable, Identifiable {
    /// The server's id (cleaned like a path segment): stable across launches and devices.
    var id: String
    /// The kind of action that waits («إرسال عرض سعر»), as the person's own Today screen shows it.
    var kind: String
    /// 0 low, 1 medium, 2 high, 3 critical.
    var risk: Int
    var requestedAt: Date?
    /// The closed kind the widgets show ("refund" | "money" | "records" | "external" | "other").
    var group: String? = nil
}

enum NahjLink {
    static let scheme = "nahj"
    /// A destination id can hold «/», «:» or «?»: it travels percent-encoded so the URL always parses and round-trips.
    static func url(_ destination: String) -> URL {
        let safe = destination.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "\(scheme)://open/\(safe)") ?? URL(string: "\(scheme)://open")!
    }
    /// `nahj://open/<id>` -> `<id>`; nothing for any other shape.
    static func destination(from url: URL) -> String? {
        guard url.scheme == scheme, url.host == "open" else { return nil }
        let raw = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        return raw.isEmpty ? nil : raw
    }
    /// `nahj://review` or `nahj://review/<id>`: the Live Activity's «راجِع الآن».
    static func review(_ id: String?) -> URL {
        let safe = id?.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "\(scheme)://review" + (safe.isEmpty ? "" : "/\(safe)")) ?? URL(string: "\(scheme)://review")!
    }
    static func isReview(_ url: URL) -> Bool { url.scheme == scheme && url.host == "review" }
    static func reviewTarget(_ url: URL) -> String? {
        guard isReview(url) else { return nil }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let raw = String(url.path.drop { $0 == "/" })
        return !raw.isEmpty && raw.allSatisfy(allowed.contains) ? raw : nil
    }
    /// Only destinations this app knows; a link can never name anything else.
    static func allowed(_ id: String, among known: [String]) -> String? { known.contains(id) ? id : nil }
}
