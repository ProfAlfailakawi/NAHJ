import Foundation

// MARK: - What the Home Screen widgets show
//
// The server's answer (server/widget.ts) has this shape: counts, words from closed lists, a case code and the name of its
// procedure. No person, no case title, no contact, no amount. Foundation only, so the unit tests run it.

struct NahjGlanceItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String
    /// "refund" | "money" | "records" | "external" | "other" (the app's own briefing gives its action name).
    var kind: String
    var risk: Int
    var since: Int? = nil
}

struct NahjGlanceApprovals: Codable, Equatable, Sendable {
    var n: Int
    /// The highest risk waiting: 0 low … 3 critical.
    var risk: Int
    var since: Int? = nil
    var items: [NahjGlanceItem] = []
}

struct NahjGlanceTask: Codable, Equatable, Sendable {
    var code: String
    var label: String
    var state: String
}

struct NahjGlanceWork: Codable, Equatable, Sendable {
    var open: Int
    var escalated: Int
    var next: NahjGlanceTask? = nil
}

struct NahjGlanceHealth: Codable, Equatable, Sendable {
    var running: Int
    var stopped: Int
    var paused: Bool
    var pausedAt: Int? = nil
}

struct NahjGlance: Codable, Equatable, Sendable {
    var english: Bool
    /// Nil: this account decides nothing (or a Focus hides it).
    var approvals: NahjGlanceApprovals? = nil
    var work: NahjGlanceWork? = nil
    var health: NahjGlanceHealth? = nil
    /// Set on this phone only.
    var hiddenByFocus: Bool? = nil

    static let limits = GlanceLimits(oldMinutes: 60, expiredMinutes: 180)

    /// An idle widget is asked again before its reading turns old (the shared schedule alone would wait four hours).
    static func reload(now: Date, active: Bool, failed: Bool) -> Date {
        min(GlanceSchedule.reload(now: now, active: active, failed: failed), now.addingTimeInterval(limits.old - 10 * 60))
    }

    var active: Bool { (approvals?.n ?? 0) > 0 || health?.paused == true }

    func masked(showApprovals: Bool) -> NahjGlance {
        guard !showApprovals else { return self }
        var out = self
        out.approvals = nil
        out.hiddenByFocus = true
        return out
    }

    /// Only the app's own briefing is known (not enrolled yet, or the server's reading is switched off). `history` is a
    /// still-fresh server reading: an old one is never carried under the briefing's newer time.
    init(briefing b: NahjBriefing, history: NahjGlance? = nil) {
        english = !b.arabic
        let decider = ["owner", "admin", "manager"].contains(b.role)
        if decider || !b.approvals.isEmpty {
            let items = b.approvals.map {
                NahjGlanceItem(id: $0.id, kind: $0.group ?? "other", risk: $0.risk, since: $0.requestedAt.map { Int($0.timeIntervalSince1970) })
            }
            approvals = NahjGlanceApprovals(n: b.waiting ?? items.count, risk: items.map(\.risk).max() ?? 0,
                                            since: b.oldest.map { Int($0.timeIntervalSince1970) } ?? items.compactMap(\.since).min(), items: items)
        }
        work = NahjGlanceWork(open: b.secondary, escalated: history?.work?.escalated ?? 0, next: history?.work?.next)
        health = history?.health
    }

    init(english: Bool, approvals: NahjGlanceApprovals? = nil, work: NahjGlanceWork? = nil, health: NahjGlanceHealth? = nil) {
        self.english = english
        self.approvals = approvals
        self.work = work
        self.health = health
    }

    /// The server's reading, unless the app has written something newer since it was fetched.
    static func current(saved: GlanceSaved<NahjGlance>?, briefing: NahjBriefing?, now: Date) -> (reading: NahjGlance, checkedAt: Date)? {
        let briefing = briefing.flatMap { $0.account.isEmpty ? nil : $0 }
        if let saved, briefing == nil || saved.checkedAt.addingTimeInterval(5 * 60) >= briefing!.updatedAt { return (saved.reading, saved.checkedAt) }
        return briefing.map { b in
            let fresh = saved.map { limits.age(of: $0.checkedAt, at: now) == .fresh } ?? false
            return (NahjGlance(briefing: b, history: fresh ? saved?.reading : nil), b.updatedAt)
        }
    }
}

enum NahjGlanceState: Equatable {
    case signedOut
    case reading(NahjGlance, age: GlanceAge, checkedAt: Date)

    static func of(_ current: (reading: NahjGlance, checkedAt: Date)?, now: Date) -> NahjGlanceState {
        guard let current else { return .signedOut }
        return .reading(current.reading, age: NahjGlance.limits.age(of: current.checkedAt, at: now), checkedAt: current.checkedAt)
    }
    /// The reading while its numbers may still be shown.
    var shown: NahjGlance? { if case .reading(let g, let age, _) = self, age != .expired { return g }; return nil }
    var old: Bool { if case .reading(_, .old, _) = self { return true }; return false }
    var english: Bool? { if case .reading(let g, _, _) = self { return g.english }; return nil }
}

enum NahjGlanceWords {
    static func say(_ ar: String, _ en: String, _ english: Bool) -> String { english ? en : ar }

    static func risk(_ r: Int, english: Bool) -> String {
        switch r {
        case 3...: return say("حرج", "Critical", english)
        case 2: return say("عالي", "High", english)
        case 1: return say("متوسط", "Medium", english)
        default: return say("منخفض", "Low", english)
        }
    }

    static func kind(_ k: String, english: Bool) -> String {
        switch k {
        case "refund": return say("استرداد", "Refund", english)
        case "money": return say("إجراء مالي", "Money action", english)
        case "records": return say("بيانات وسجلات", "Records", english)
        case "external": return say("إرسال خارجي", "Outbound send", english)
        case "other", "": return say("طلب اعتماد", "Approval request", english)
        default: return k
        }
    }

    static func state(_ s: String, english: Bool) -> String {
        switch s {
        case "escalated": return say("مُصعَّد إليك", "Escalated", english)
        case "waiting_approval": return say("ينتظر اعتماداً", "Awaiting approval", english)
        case "waiting_documents": return say("ينتظر مستندات", "Awaiting documents", english)
        case "collecting_data": return say("جمع البيانات", "Collecting data", english)
        case "queued": return say("في الطابور", "Queued", english)
        default: return say("قيد التنفيذ", "Running", english)
        }
    }

    static func waiting(_ n: Int, english: Bool) -> String {
        if english { return n == 0 ? "Nothing waits for you" : n == 1 ? "1 seal waiting" : "\(n) seals waiting" }
        switch n {
        case 0: return "لا ختم ينتظرك"
        case 1: return "ختم واحد ينتظرك"
        case 2: return "ختمان ينتظرانك"
        case 3...10: return "\(n) أختام تنتظرك"
        default: return "\(n) ختماً ينتظرك"
        }
    }

    static func open(_ n: Int, english: Bool) -> String {
        if english { return n == 0 ? "No open cases" : n == 1 ? "1 open case" : "\(n) open cases" }
        switch n {
        case 0: return "لا حالات مفتوحة"
        case 1: return "حالة مفتوحة واحدة"
        case 2: return "حالتان مفتوحتان"
        case 3...10: return "\(n) حالات مفتوحة"
        default: return "\(n) حالة مفتوحة"
        }
    }

    static func health(_ h: NahjGlanceHealth, english: Bool) -> String {
        if h.paused { return say("الإيقاف الطارئ فعّال", "Emergency stop on", english) }
        if h.stopped > 0 { return say("بعض المهارات موقوفة", "Some skills stopped", english) }
        if h.running == 0 { return say("لا مهارات عاملة بعد", "No running skills yet", english) }
        return say("الأتمتة تعمل", "Automation is running", english)
    }

    /// How long the oldest has waited, in one short phrase.
    static func age(since: Int?, now: Date, english: Bool) -> String? {
        guard let since else { return nil }
        let minutes = max(0, Int(now.timeIntervalSince1970) - since) / 60
        if minutes < 60 { return say("منذ \(max(1, minutes)) د", "\(max(1, minutes))m", english) }
        if minutes < 48 * 60 { return say("منذ \(minutes / 60) س", "\(minutes / 60)h", english) }
        return say("منذ \(minutes / 1440) يوماً", "\(minutes / 1440)d", english)
    }

    /// «14:05», «أمس 14:05» or «15/12»: a fixed moment, so a widget drawn once never goes wrong with time.
    static func stamp(_ at: Date, now: Date, english: Bool, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: at), to: calendar.startOfDay(for: now)).day ?? 0
        f.dateFormat = days <= 1 ? "H:mm" : "d/M"
        return days == 1 ? say("أمس ", "Yesterday ", english) + f.string(from: at) : f.string(from: at)
    }
}
