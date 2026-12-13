import Foundation

// MARK: - What NAHJ says on the wrist (the reading, both ends)
//
// The iPhone builds one `WatchSnapshot` (the shared kit's wire format) from what it already holds:
//   • «اليوم»'s list of approval requests (the same list the Lock Screen card and the widgets read), reduced to the general
//     kind from the closed list, the risk level and when it was asked. Never the case title, the contact, the action's own
//     wording, an amount or who asked;
//   • the server's live moments the app already reads for the Lock Screen card (`/api/push/live-moments`): whether the
//     emergency stop is on, how many skills it stopped, how many tasks are escalated. Numbers only;
//   • for an employee: the stage of their own latest request (waiting, approved, not approved) and the progress percent of
//     the case it belongs to. No title, no name.
// Each waiting request is one `WatchItem` (`source` "ap", `code` its kind, `state` its risk, `count` when it was asked in
// seconds since 1970, dated 1970 so the kit's day, timeline and relevance never count it). One marker item (`source` "nf")
// spans the reading's day and its id changes with what the face says, so the kit spends a complication transfer only when
// the face would change. Everything else rides in `term`: `n1;r=d;w=4;e=1;es=…;k=3;x=2` (decider) or `n1;r=e;q=1;p=60`
// (employee). Foundation only, so the unit tests run this very file.
//
// The watch decides nothing: no approval, no rejection, no stop or resume. Every such step opens on the iPhone.

/// Who the wrist speaks to. Fail closed: a role this build does not know gets nothing.
enum NahjWristRole: String, Equatable, CaseIterable {
    /// admin, owner, manager: the people who decide requests.
    case decider = "d"
    /// operator: an employee who raises requests and follows their own.
    case employee = "e"
    /// viewer, partner, anyone else: nothing crosses for them.
    case none = "x"

    static func of(_ raw: String?) -> NahjWristRole {
        switch (raw ?? "").lowercased() {
        case "admin", "owner", "manager": return .decider
        case "operator": return .employee
        default: return .none
        }
    }
}

/// The stage of the employee's own latest request.
enum NahjRequestStage: Int, Equatable, CaseIterable {
    case none = 0, waiting = 1, approved = 2, rejected = 3

    /// The server's status word; anything else is no stage.
    static func of(status: String) -> NahjRequestStage {
        switch status.lowercased() {
        case "pending": return .waiting
        case "approved": return .approved
        case "rejected": return .rejected
        default: return .none
        }
    }
}

/// The closed list of general kinds (the same five as the Lock Screen card's `NahjLiveRules.kind`). Anything else is «other».
enum NahjWristKind {
    static let all = ["refund", "money", "records", "external", "other"]
    static func clean(_ raw: String) -> String { all.contains(raw) ? raw : "other" }
}

/// One request that waits for the decider, as the wrist knows it: a kind, a risk level, and when it was asked.
struct NahjWaitingRow: Equatable {
    /// One of `NahjWristKind.all`.
    var kind: String
    /// 0 low, 1 medium, 2 high, 3 critical.
    var risk: Int
    var askedAt: Date?

    init(kind: String, risk: Int, askedAt: Date?) {
        self.kind = NahjWristKind.clean(kind)
        self.risk = min(max(risk, 0), 3)
        self.askedAt = askedAt
    }
}

/// The plain facts that ride in the snapshot's `term`.
struct NahjWristFacts: Equatable {
    var role: NahjWristRole = .none
    /// How many requests wait for the decider in all (the rows that cross are at most `NahjWristBuilder.maxRows`).
    var waiting = 0
    var emergencyOn = false
    /// When the emergency stop began, in seconds since 1970 (0: unknown). It names the stop for the once-only haptic.
    var emergencySince = 0
    var skillsStopped = 0
    var escalated = 0
    var request: NahjRequestStage = .none
    /// The progress of the case the employee's latest request belongs to, 0 to 100; nil when unknown.
    var percent: Int?

    static let tag = "n1"

    init(role: NahjWristRole = .none, waiting: Int = 0, emergencyOn: Bool = false, emergencySince: Int = 0, skillsStopped: Int = 0,
         escalated: Int = 0, request: NahjRequestStage = .none, percent: Int? = nil) {
        self.role = role; self.waiting = waiting; self.emergencyOn = emergencyOn; self.emergencySince = emergencySince
        self.skillsStopped = skillsStopped; self.escalated = escalated; self.request = request; self.percent = percent
        self = filtered
    }

    /// Only what this role may see: a decider never carries an employee's request, an employee never the approvals or the stop.
    var filtered: NahjWristFacts {
        var f = NahjWristFacts.blank
        f.role = role
        switch role {
        case .decider:
            f.waiting = min(max(waiting, 0), 999)
            f.emergencyOn = emergencyOn
            f.emergencySince = emergencyOn ? max(emergencySince, 0) : 0
            f.skillsStopped = emergencyOn ? min(max(skillsStopped, 0), 999) : 0
            f.escalated = min(max(escalated, 0), 999)
        case .employee:
            f.request = request
            f.percent = percent.map { min(max($0, 0), 100) }
        case .none:
            break
        }
        return f
    }

    private static var blank: NahjWristFacts {
        var f = NahjWristFacts(uncheckedRole: .none)
        f.percent = nil
        return f
    }

    private init(uncheckedRole: NahjWristRole) { role = uncheckedRole }

    var term: String {
        var parts = [Self.tag, "r=\(role.rawValue)"]
        switch role {
        case .decider:
            parts += ["w=\(waiting)", "e=\(emergencyOn ? 1 : 0)", "es=\(emergencySince)", "k=\(skillsStopped)", "x=\(escalated)"]
        case .employee:
            parts += ["q=\(request.rawValue)", "p=\(percent ?? -1)"]
        case .none:
            break
        }
        return parts.joined(separator: ";")
    }

    /// Anything that is not this version's term reads as no facts (nothing for this role), never as a guess.
    init?(term: String) {
        let parts = term.split(separator: ";").map(String.init)
        guard parts.first == Self.tag else { return nil }
        var f = NahjWristFacts(uncheckedRole: .none)
        for p in parts.dropFirst() {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2 else { continue }
            if kv[0] == "r" { f.role = NahjWristRole(rawValue: kv[1]) ?? .none; continue }
            guard let n = Int(kv[1]) else { continue }
            switch kv[0] {
            case "w": f.waiting = n
            case "e": f.emergencyOn = n == 1
            case "es": f.emergencySince = n
            case "k": f.skillsStopped = n
            case "x": f.escalated = n
            case "q": f.request = NahjRequestStage(rawValue: n) ?? .none
            case "p": f.percent = n >= 0 ? n : nil
            default: break
            }
        }
        self = f.filtered
    }
}

/// What the iPhone hands the builder: already computed from its own lists (see `NahjWatchLink` in the iPhone app).
struct NahjWristInput: Equatable {
    var role: NahjWristRole
    /// The requests that wait for this person to decide: never one they raised themselves.
    var waiting: [NahjWaitingRow] = []
    var emergencyOn = false
    var emergencySince: Date?
    var skillsStopped = 0
    var escalated = 0
    var request: NahjRequestStage = .none
    var percent: Int?
}

/// One approval request as the iPhone's own list holds it, already reduced by the iPhone to what the wrist may know.
struct NahjWristApproval: Equatable {
    /// The general kind, from the closed list (`NahjLiveRules.kind` on the iPhone).
    var kind: String
    var risk: Int
    /// When it was asked; nil when the server's time could not be read (a seed or a display text: not a real request).
    var askedAt: Date?
    /// The server's status word (`pending`, `approved`, `rejected`).
    var status: String
    /// Raised by the person signed in.
    var mine: Bool
    /// This person's role may decide it (the server's own rule, `NahjLiveRules.canDecide`).
    var decidable: Bool
    /// The case it belongs to (only to look up that case's progress; it never crosses).
    var workItemID: String
}

/// What the server's live moments say (the list the iPhone already reads for the Lock Screen card).
struct NahjWristMoments: Equatable {
    var emergencyOn = false
    var emergencySince: Date?
    var skillsStopped = 0
    var escalated = 0
}

/// From the iPhone's lists to the wrist's input: the role decides what is even looked at.
enum NahjWristInputBuild {
    static func input(role: String?, demo: Bool, approvals: [NahjWristApproval], progress: [String: Int],
                      moments: NahjWristMoments?, now: Date) -> NahjWristInput {
        // A demonstration is not the person's work: nothing of it is drawn as if it were real.
        let r = demo ? NahjWristRole.none : NahjWristRole.of(role)
        var out = NahjWristInput(role: r)
        switch r {
        case .decider:
            // 6.9: what the person raised themselves is not «waiting for you», whoever they are.
            out.waiting = approvals.filter { $0.status.lowercased() == "pending" && $0.decidable && !$0.mine && $0.askedAt != nil }
                .map { NahjWaitingRow(kind: $0.kind, risk: $0.risk, askedAt: $0.askedAt.map { min($0, now) }) }
            if let m = moments {
                out.emergencyOn = m.emergencyOn
                out.emergencySince = m.emergencyOn ? m.emergencySince.map { min($0, now) } : nil
                out.skillsStopped = m.emergencyOn ? m.skillsStopped : 0
                out.escalated = m.escalated
            }
        case .employee:
            let mine = approvals.filter(\.mine)
            if let latest = mine.max(by: { ($0.askedAt ?? .distantPast) < ($1.askedAt ?? .distantPast) }) {
                out.request = NahjRequestStage.of(status: latest.status)
                out.percent = latest.workItemID.isEmpty ? nil : progress[latest.workItemID]
            }
        case .none:
            break
        }
        return out
    }
}

// MARK: - The iPhone side

enum NahjWristBuilder {
    static let rowSource = "ap"
    static let markSource = "nf"
    /// The list on the wrist: kind and age, the most urgent first. More than this stays on the iPhone («و3 غيرها»).
    static let maxRows = 8

    /// Most urgent first: the highest risk, then the oldest (as the Lock Screen card picks its request).
    static func ordered(_ rows: [NahjWaitingRow]) -> [NahjWaitingRow] {
        rows.sorted { a, b in
            if a.risk != b.risk { return a.risk > b.risk }
            return (a.askedAt ?? .distantFuture) < (b.askedAt ?? .distantFuture)
        }
    }

    static func facts(_ input: NahjWristInput) -> NahjWristFacts {
        NahjWristFacts(role: input.role, waiting: input.waiting.count, emergencyOn: input.emergencyOn,
                       emergencySince: input.emergencySince.map { Int($0.timeIntervalSince1970) } ?? 0,
                       skillsStopped: input.skillsStopped, escalated: input.escalated, request: input.request, percent: input.percent)
    }

    /// A signed-in reading for this person's role.
    static func snapshot(_ input: NahjWristInput, readAt: Date, now: Date, zone: TimeZone) -> WatchSnapshot {
        let facts = facts(input)
        var items: [WatchItem] = []
        if input.role == .decider {
            let epoch = Date(timeIntervalSince1970: 0)
            items = ordered(input.waiting).prefix(maxRows).enumerated().map { i, r in
                WatchItem(id: "\(rowSource)\(i + 1)", source: rowSource, title: "", code: r.kind, place: "",
                          start: epoch, end: epoch.addingTimeInterval(1), state: "r\(r.risk)",
                          count: r.askedAt.map { max(Int($0.timeIntervalSince1970), 0) } ?? 0)
            }
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let dayStart = cal.startOfDay(for: readAt)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 3600)
        items.append(WatchItem(id: markID(facts), source: markSource, title: "", code: "", place: "", start: dayStart, end: dayEnd))
        return .make(readAt: readAt, sentAt: now, zone: zone, term: facts.term, weekend: false, all: items, badge: nil)
    }

    /// The marker's id: it changes exactly when what the face shows changes.
    static func markID(_ f: NahjWristFacts) -> String {
        switch f.role {
        case .decider: return "nf-d-\(f.waiting)-\(f.emergencyOn ? 1 : 0)-\(f.escalated)"
        case .employee: return "nf-e-\(f.request.rawValue)-\(f.percent ?? -1)"
        case .none: return "nf-x"
        }
    }
}

// MARK: - The wrist side

/// The one thing a face shows.
enum NahjFace: Equatable {
    /// A decider: how many requests wait, whether the emergency stop is on, how many tasks are escalated.
    case waiting(count: Int, emergency: Bool, escalated: Int)
    /// An employee: the progress of their task (when known) and the stage of their latest request.
    case mine(percent: Int?, stage: NahjRequestStage)
    /// Nothing to say yet, signed out, an old reading, or nothing for this role: the kit's states.
    case state(WatchDay)
}

enum NahjWrist {
    /// After this long without a new reading the count is not shown (the Lock Screen card's own three hours).
    static let trustFor: TimeInterval = 3 * 3600

    static func facts(of s: WatchSnapshot?) -> NahjWristFacts {
        s.flatMap { NahjWristFacts(term: $0.term) } ?? NahjWristFacts()
    }

    /// The waiting requests that crossed, most urgent first.
    static func rows(of s: WatchSnapshot?) -> [NahjWaitingRow] {
        guard let s, facts(of: s).role == .decider else { return [] }
        let rows = s.items.filter { $0.source == NahjWristBuilder.rowSource }.map { i -> NahjWaitingRow in
            let risk = Int(i.state.dropFirst()) ?? 0
            return NahjWaitingRow(kind: i.code, risk: risk, askedAt: i.count > 0 ? Date(timeIntervalSince1970: TimeInterval(i.count)) : nil)
        }
        return NahjWristBuilder.ordered(rows)
    }

    /// How many waiting requests did not cross (they are on the iPhone only).
    static func beyond(of s: WatchSnapshot?) -> Int {
        max(facts(of: s).waiting - rows(of: s).count, 0)
    }

    /// When the oldest waiting request was asked.
    static func oldest(of s: WatchSnapshot?) -> Date? { rows(of: s).compactMap(\.askedAt).min() }

    static func isTrusted(_ s: WatchSnapshot, at now: Date) -> Bool {
        let age = now.timeIntervalSince(s.readAt)
        return age <= trustFor && age >= -5 * 60
    }

    static func face(_ s: WatchSnapshot?, at now: Date) -> NahjFace {
        guard let s else { return .state(.waiting) }
        if s.status == .signedOut { return .state(.signedOut) }
        // An old count is never drawn as if it were now: «قراءة قديمة» with the time of the last update.
        guard isTrusted(s, at: now) else { return .state(.stale(s.readAt)) }
        let f = facts(of: s)
        switch f.role {
        case .decider: return .waiting(count: f.waiting, emergency: f.emergencyOn, escalated: f.escalated)
        case .employee: return .mine(percent: f.percent, stage: f.request)
        case .none: return .state(.empty)
        }
    }

    /// When what the faces say changes on its own: the moment the reading turns old, and midnight.
    static func timelineDates(_ s: WatchSnapshot?, from now: Date) -> [Date] {
        guard let s else { return [now] }
        let dates: Set<Date> = [s.readAt.addingTimeInterval(trustFor), s.nextDay(after: now)]
        return [now] + dates.filter { $0 > now }.sorted()
    }

    /// How much the Smart Stack wants the card: the emergency stop first, then escalated tasks, then a count that waits
    /// (warmer as the oldest one ages), then an employee's fresh decision. Zero when nothing needs the person.
    static func relevance(_ s: WatchSnapshot?, at now: Date) -> Float {
        switch face(s, at: now) {
        case .waiting(let n, let emergency, let escalated):
            if emergency { return 1 }
            if escalated > 0 { return 0.8 }
            guard n > 0 else { return 0 }
            let age = oldest(of: s).map { now.timeIntervalSince($0) }
            switch WatchWaiting.heat(count: n, oldestAge: age) {
            case .hot: return 0.7
            case .warm: return 0.5
            case .cool: return 0.3
            }
        case .mine(_, let stage):
            switch stage {
            case .approved, .rejected: return 0.5
            case .waiting: return 0.2
            case .none: return 0
            }
        case .state: return 0
        }
    }

    /// The span the Smart Stack should consider: while the reading is trusted and it has something for the person.
    static func relevantSpans(_ s: WatchSnapshot?, from now: Date) -> [DateInterval] {
        guard let s, relevance(s, at: now) > 0 else { return [] }
        let end = s.readAt.addingTimeInterval(trustFor)
        return end > now ? [DateInterval(start: now, end: end)] : []
    }
}
