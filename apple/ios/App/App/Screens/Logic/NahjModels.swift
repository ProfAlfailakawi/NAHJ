import Foundation

// MARK: - What the server answers (the screens' copy of the shapes in src/types/index.ts)
//
// Only the fields a native screen reads are declared; everything else the server sends is ignored.
// Every field the server could leave out is optional, so a newer server never breaks an older app.
// Pure Foundation: the unit tests (apple/NativeTests) run this very file.

enum NLang {
    static func pick(_ ar: String, _ en: String, arabic: Bool) -> String { arabic ? ar : en }
}

// MARK: Tolerant numbers (the server sends 3 or 3.0 for the same thing)

private extension KeyedDecodingContainer {
    func flexInt(_ key: Key) -> Int? {
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: key), d.isFinite { return Int(d.rounded()) }
        return nil
    }
    func flexDouble(_ key: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Double(s) }
        return nil
    }
    func text(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        return nil
    }
}

// MARK: The page's snapshot (window.__nativeData)

struct NPageData: Equatable {
    var account: String?
    var authenticated: Bool
    var role: String?
    var arabic: Bool
    var approval: String?
    var demo: Bool

    static func decode(_ any: Any?) -> NPageData? {
        guard let d = any as? [String: Any], (d["v"] as? Int) == 1 else { return nil }
        let account = (d["account"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return NPageData(account: account, authenticated: (d["authenticated"] as? Bool) ?? false,
                         role: d["role"] as? String, arabic: (d["locale"] as? String) != "en",
                         approval: (d["approval"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                         demo: (d["demo"] as? Bool) ?? false)
    }
}

// MARK: Work

struct NTimelineEntry: Codable, Hashable {
    var time: String
    var actor: String
    var title: String
    var details: String?
    var badge: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        time = c.text(.time) ?? ""
        actor = c.text(.actor) ?? "system"
        title = c.text(.title) ?? ""
        details = c.text(.details)
        badge = c.text(.badge)
    }
    enum Keys: String, CodingKey { case time, actor, title, details, badge }
}

struct NWorkItem: Codable, Hashable, Identifiable {
    var id: String
    var code: String
    var title: String
    var skillName: String
    var contactName: String
    var state: String
    var riskLevel: String
    var assignedMode: String
    var progressPercent: Int
    var currentStepTitle: String
    var timeline: [NTimelineEntry]
    /// `details.channel` ("simulator" cases are never counted outside the app).
    var channel: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        channel = (try? c.nestedContainer(keyedBy: DetailKeys.self, forKey: .details).decodeIfPresent(String.self, forKey: .channel)) ?? c.text(.channel)
        id = try c.decode(String.self, forKey: .id)
        code = c.text(.code) ?? id
        title = c.text(.title) ?? ""
        skillName = c.text(.skillName) ?? ""
        contactName = c.text(.contactName) ?? ""
        state = c.text(.state) ?? "queued"
        riskLevel = c.text(.riskLevel) ?? "low"
        assignedMode = c.text(.assignedMode) ?? "ai"
        progressPercent = c.flexInt(.progressPercent) ?? 0
        currentStepTitle = c.text(.currentStepTitle) ?? ""
        timeline = (try? c.decodeIfPresent([NTimelineEntry].self, forKey: .timeline)) ?? []
    }
    enum Keys: String, CodingKey { case id, code, title, skillName, contactName, state, riskLevel, assignedMode, progressPercent, currentStepTitle, timeline, details, channel }
    enum DetailKeys: String, CodingKey { case channel }
    enum CodingKeys: String, CodingKey { case id, code, title, skillName, contactName, state, riskLevel, assignedMode, progressPercent, currentStepTitle, timeline, channel }

    /// The name the page shows on a card: the person, else the case's own title.
    var displayName: String { contactName.isEmpty ? title : contactName }
    var isAI: Bool { assignedMode == "ai" }
}

struct NWorkList: Codable, Equatable {
    var workItems: [NWorkItem]
    static func == (a: NWorkList, b: NWorkList) -> Bool { a.workItems == b.workItems }
}

/// The answer of takeover / resume-ai: the changed item.
struct NWorkItemAnswer: Decodable { var item: NWorkItem? }

// MARK: Approvals

struct NApproval: Codable, Hashable, Identifiable {
    var id: String
    var workItemId: String
    var workTitle: String
    var actionName: String
    var reasonCode: String
    var reasonDescription: String
    var riskLevel: String
    var requiredRole: String
    var requestedAt: String
    var status: String
    /// Who raised it (an account id) and through which channel (`payload.channel`, e.g. "mcp").
    var requestedBy: String?
    var channel: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        workItemId = c.text(.workItemId) ?? ""
        workTitle = c.text(.workTitle) ?? ""
        actionName = c.text(.actionName) ?? ""
        reasonCode = c.text(.reasonCode) ?? ""
        reasonDescription = c.text(.reasonDescription) ?? ""
        riskLevel = c.text(.riskLevel) ?? "low"
        requiredRole = c.text(.requiredRole) ?? ""
        requestedAt = c.text(.requestedAt) ?? ""
        status = c.text(.status) ?? "pending"
        requestedBy = c.text(.requestedBy)
        if let p = try? c.nestedContainer(keyedBy: PayloadKeys.self, forKey: .payload) { channel = try? p.decodeIfPresent(String.self, forKey: .channel) }
    }
    enum Keys: String, CodingKey { case id, workItemId, workTitle, actionName, reasonCode, reasonDescription, riskLevel, requiredRole, requestedAt, status, requestedBy, payload }
    enum PayloadKeys: String, CodingKey { case channel }

    /// Written back in the shape it is read (the offline cache decodes it again).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id); try c.encode(workItemId, forKey: .workItemId); try c.encode(workTitle, forKey: .workTitle)
        try c.encode(actionName, forKey: .actionName); try c.encode(reasonCode, forKey: .reasonCode)
        try c.encode(reasonDescription, forKey: .reasonDescription); try c.encode(riskLevel, forKey: .riskLevel)
        try c.encode(requiredRole, forKey: .requiredRole); try c.encode(requestedAt, forKey: .requestedAt)
        try c.encode(status, forKey: .status); try c.encodeIfPresent(requestedBy, forKey: .requestedBy)
        if let channel { var p = c.nestedContainer(keyedBy: PayloadKeys.self, forKey: .payload); try p.encode(channel, forKey: .channel) }
    }

    var isPending: Bool { status == "pending" }
    /// Same rule as the page and the server (`reasonRequiredFor`): high and critical need a written reason.
    var reasonRequiredByRisk: Bool { riskLevel == "high" || riskLevel == "critical" }
}

struct NApprovalList: Codable, Equatable {
    var approvalRequests: [NApproval]
}

struct NDecisionRecord: Codable, Equatable {
    struct Skill: Codable, Equatable {
        var id: String?
        var name: String
        var version: Int?
        var changeSummary: String?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = c.text(.id); name = c.text(.name) ?? ""; version = c.flexInt(.version); changeSummary = c.text(.changeSummary)
        }
        enum Keys: String, CodingKey { case id, name, version, changeSummary }
    }
    struct Policy: Codable, Equatable {
        var code: String
        var description: String?
        var provenance: String?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            code = c.text(.code) ?? ""; description = c.text(.description); provenance = c.text(.provenance)
        }
        enum Keys: String, CodingKey { case code, description, provenance }
    }
    struct Evidence: Codable, Equatable, Hashable {
        var label: String; var value: String
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            label = c.text(.label) ?? ""; value = c.text(.value) ?? ""
        }
        enum Keys: String, CodingKey { case label, value }
    }
    struct Preview: Codable, Equatable, Hashable {
        var field: String; var before: String; var after: String
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            field = c.text(.field) ?? ""; before = c.text(.before) ?? ""; after = c.text(.after) ?? ""
        }
        enum Keys: String, CodingKey { case field, before, after }
    }
    struct Compliance: Codable, Equatable {
        var redactedFields: [String]?
    }
    var skill: Skill?
    var policy: Policy?
    var evidence: [Evidence]
    var preview: [Preview]
    var compliance: Compliance?
    var reasonRequired: Bool?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        skill = try? c.decodeIfPresent(Skill.self, forKey: .skill)
        policy = try? c.decodeIfPresent(Policy.self, forKey: .policy)
        evidence = (try? c.decodeIfPresent([Evidence].self, forKey: .evidence)) ?? []
        preview = (try? c.decodeIfPresent([Preview].self, forKey: .preview)) ?? []
        compliance = try? c.decodeIfPresent(Compliance.self, forKey: .compliance)
        reasonRequired = try? c.decodeIfPresent(Bool.self, forKey: .reasonRequired)
    }
    enum Keys: String, CodingKey { case skill, policy, evidence, preview, compliance, reasonRequired }
}

struct NRecordAnswer: Codable, Equatable { var record: NDecisionRecord? }

enum NApprovals {
    static func pending(_ list: [NApproval]) -> [NApproval] { list.filter(\.isPending) }

    /// workItemId -> the pending approval that holds it (the page's `approvalByWork`).
    static func byWork(_ list: [NApproval]) -> [String: String] {
        Dictionary(pending(list).map { ($0.workItemId, $0.id) }, uniquingKeysWith: { first, _ in first })
    }

    /// The reason the page asks for: required by the record when it arrived, else by risk; at least 3 characters.
    static func reasonRequired(approval: NApproval, record: NDecisionRecord?) -> Bool {
        record?.reasonRequired ?? approval.reasonRequiredByRisk
    }
    static func reasonMissing(required: Bool, reason: String) -> Bool {
        required && reason.trimmingCharacters(in: .whitespacesAndNewlines).count < 3
    }
    /// What goes to POST /approvals/:id/decide.
    static func decisionBody(approved: Bool, reason: String) -> [String: Any] {
        ["decision": approved ? "approved" : "rejected", "comments": String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))]
    }
}

// MARK: Learn

struct NMethod: Codable, Hashable {
    var name: String
    var percentage: Double
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        name = c.text(.name) ?? ""; percentage = c.flexDouble(.percentage) ?? 0
    }
    enum Keys: String, CodingKey { case name, percentage }
}

struct NClarification: Codable, Hashable, Identifiable {
    var id: String
    var question: String
    var options: [String]
    var selectedAnswer: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        question = c.text(.question) ?? ""
        options = (try? c.decodeIfPresent([String].self, forKey: .options)) ?? []
        selectedAnswer = c.text(.selectedAnswer)
    }
    enum Keys: String, CodingKey { case id, question, options, selectedAnswer }
}

struct NProposal: Codable, Hashable, Identifiable {
    var id: String
    var type: String
    var title: String
    var titleEn: String?
    var observedCasesCount: Int
    var summary: String
    var status: String
    var methodA: NMethod?
    var methodB: NMethod?
    var details: String?
    var clarifications: [NClarification]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        type = c.text(.type) ?? "improvement"
        title = c.text(.title) ?? ""
        titleEn = c.text(.titleEn)
        observedCasesCount = c.flexInt(.observedCasesCount) ?? 0
        summary = c.text(.summary) ?? ""
        status = c.text(.status) ?? "pending"
        clarifications = (try? c.decodeIfPresent([NClarification].self, forKey: .clarifications)) ?? []
        let e = try? c.nestedContainer(keyedBy: EvKeys.self, forKey: .evidence)
        methodA = try? e?.decodeIfPresent(NMethod.self, forKey: .methodA)
        methodB = try? e?.decodeIfPresent(NMethod.self, forKey: .methodB)
        details = e?.text(.details)
    }
    enum Keys: String, CodingKey { case id, type, title, titleEn, observedCasesCount, summary, status, evidence, clarifications }
    enum EvKeys: String, CodingKey { case methodA, methodB, details }

    /// The cache keeps the server's own shape (evidence nested), so a cached reading decodes the same way as a fresh one.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id); try c.encode(type, forKey: .type); try c.encode(title, forKey: .title)
        try c.encodeIfPresent(titleEn, forKey: .titleEn); try c.encode(observedCasesCount, forKey: .observedCasesCount)
        try c.encode(summary, forKey: .summary); try c.encode(status, forKey: .status)
        try c.encode(clarifications, forKey: .clarifications)
        var e = c.nestedContainer(keyedBy: EvKeys.self, forKey: .evidence)
        try e.encodeIfPresent(methodA, forKey: .methodA); try e.encodeIfPresent(methodB, forKey: .methodB)
        try e.encodeIfPresent(details, forKey: .details)
    }

    var isPending: Bool { status == "pending" }
    var isConflict: Bool { type == "conflict" || type == "process_drift" }
}

struct NLearnList: Codable, Equatable { var proposals: [NProposal] }

/// The answer of POST /learn/clarify.
struct NProposalAnswer: Decodable { var proposal: NProposal? }

struct NLearnStats: Equatable {
    var open: Int, observedCases: Int, conflicts: Int, improvements: Int, resolvedShare: Int
}

enum NLearn {
    /// Every number on the screen is derived from the signals listed on it (never a constant).
    static func stats(_ list: [NProposal]) -> NLearnStats {
        let open = list.filter(\.isPending).count
        let resolved = list.filter { !$0.isPending }.count
        return NLearnStats(
            open: open,
            observedCases: list.reduce(0) { $0 + $1.observedCasesCount },
            conflicts: list.filter(\.isConflict).count,
            improvements: list.filter { $0.type == "improvement" }.count,
            resolvedShare: list.isEmpty ? 0 : Int((Double(resolved) / Double(list.count) * 100).rounded()))
    }

    /// The question the page shows: the first unanswered one, else the first.
    static func question(of p: NProposal) -> NClarification? {
        p.clarifications.first { ($0.selectedAnswer ?? "").isEmpty } ?? p.clarifications.first
    }

    static func answerBody(proposalId: String, clarificationId: String, answer: String) -> [String: Any] {
        ["proposalId": proposalId, "clarificationId": clarificationId, "selectedAnswer": answer]
    }

    /// The page's own wording for each kind of signal.
    static func kindLabel(_ type: String, arabic: Bool) -> String {
        let t: [String: (String, String)] = [
            "new_skill": ("مهارة", "SKILL"), "conflict": ("تعارض", "CONFLICT"), "process_drift": ("انحراف", "DRIFT"),
            "improvement": ("تحسين", "BETTER"), "single_person_risk": ("خطر", "RISK"), "outdated_source": ("مصدر قديم", "STALE")]
        guard let v = t[type] else { return type }
        return arabic ? v.0 : v.1
    }
}

// MARK: Today

struct NToday: Codable, Equatable {
    struct Metrics: Codable, Equatable {
        var auditEventsToday: Int
        var hoursSavedThisMonth: Double
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            auditEventsToday = c.flexInt(.auditEventsToday) ?? 0
            hoursSavedThisMonth = c.flexDouble(.hoursSavedThisMonth) ?? 0
        }
        enum Keys: String, CodingKey { case auditEventsToday, hoursSavedThisMonth }
    }
    struct Memory: Codable, Equatable {
        var documentedSkills: Int
        var activeSkills: Int
        var singlePersonDependencies: Int
        var candidatesForAutomation: Int
        /// null = «not measurable»: the system cannot know what it was never shown. Shown as «—», never as 0.
        var undocumentedProcesses: Int?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            documentedSkills = c.flexInt(.documentedSkills) ?? 0
            activeSkills = c.flexInt(.activeSkills) ?? 0
            singlePersonDependencies = c.flexInt(.singlePersonDependencies) ?? 0
            candidatesForAutomation = c.flexInt(.candidatesForAutomation) ?? 0
            undocumentedProcesses = c.flexInt(.undocumentedProcesses)
        }
        enum Keys: String, CodingKey { case documentedSkills, activeSkills, singlePersonDependencies, candidatesForAutomation, undocumentedProcesses }
    }
    var metrics: Metrics?
    var institutionalMemoryCoverage: Memory?
}

/// The four lists the Today screen reads, with the numbers the page derives from them.
struct NTodayBundle: Codable, Equatable {
    var today: NToday
    var approvals: [NApproval]
    var proposals: [NProposal]
    var work: [NWorkItem]
    /// Policies in force (/api/governance). nil = not read: the map shows «—», never a reassuring 0.
    var policiesActive: Int? = nil
    /// Audit events per day (/api/analytics trend) when the server says the trend is available.
    var activityTrend: [Int]? = nil
    /// Practice cases (/api/practice); nil when not read.
    var practiceCount: Int? = nil

    var pendingApprovals: [NApproval] { NApprovals.pending(approvals) }
    var openProposals: [NProposal] { proposals.filter(\.isPending) }
    /// Same as `needsYou` on the page: pending approvals plus open conflicts and drifts.
    var needsYou: Int { pendingApprovals.count + openProposals.filter(\.isConflict).count }
    var activeWork: [NWorkItem] { Array(work.filter { $0.state != "completed" }.prefix(3)) }
    /// A new organisation: no cases yet, so the first screen says what to do first.
    var isFresh: Bool { work.isEmpty }
    /// Cases not yet completed (all of them, not the three shown in «work in motion»).
    var workActive: Int { NWork.notCompleted(work) }
}

// MARK: Work filters and steps

enum NWorkFilter: String, CaseIterable, Identifiable {
    case all, live, approval, done
    var id: String { rawValue }
    func title(arabic: Bool) -> String {
        switch self {
        case .all: return arabic ? "الكل" : "All"
        case .live: return arabic ? "جارية بلا قرار" : "Running, no decision"
        case .approval: return arabic ? "تحتاج قراراً" : "Needs a decision"
        case .done: return arabic ? "مكتملة" : "Completed"
        }
    }
}

struct NStep: Equatable, Identifiable {
    enum State: String { case done, current, pending, returned, blocked }
    var key: String
    var label: String
    var state: State
    var id: String { key }
}

enum NWork {
    static let flow = ["queued", "collecting_data", "waiting_documents", "waiting_approval", "executing", "completed"]

    static func matches(_ w: NWorkItem, _ f: NWorkFilter) -> Bool {
        switch f {
        case .all: return true
        case .live: return w.state != "completed" && w.state != "waiting_approval" && w.state != "escalated"
        case .approval: return w.state == "waiting_approval" || w.state == "escalated"
        case .done: return w.state == "completed"
        }
    }
    static func filter(_ items: [NWorkItem], _ f: NWorkFilter) -> [NWorkItem] { items.filter { matches($0, f) } }
    static func counts(_ items: [NWorkItem]) -> [NWorkFilter: Int] {
        Dictionary(uniqueKeysWithValues: NWorkFilter.allCases.map { ($0, filter(items, $0).count) })
    }
    static func notCompleted(_ items: [NWorkItem]) -> Int { items.filter { $0.state != "completed" }.count }

    /// The case's stages from `state` alone (the page's `workSteps`): no progress is invented.
    static func steps(_ state: String, arabic: Bool) -> [NStep] {
        func label(_ s: String) -> String { NLabels.workState(s, arabic: arabic) }
        if state == "escalated" {
            return [NStep(key: "queued", label: label("queued"), state: .done),
                    NStep(key: "escalated", label: label("escalated"), state: .returned),
                    NStep(key: "completed", label: label("completed"), state: .pending)]
        }
        if state == "needs_human_decision" {
            let gate = flow.firstIndex(of: "waiting_approval") ?? 3
            return flow.enumerated().map { i, st in
                i == gate ? NStep(key: "needs_human_decision", label: label("needs_human_decision"), state: .blocked)
                          : NStep(key: st, label: label(st), state: i < gate ? .done : .pending)
            }
        }
        if state == "human_takeover" { return [NStep(key: state, label: label(state), state: .blocked)] }
        if state == "in_progress" { return [NStep(key: state, label: label(state), state: .current)] }
        guard let at = flow.firstIndex(of: state) else { return [NStep(key: state, label: label(state), state: .pending)] }
        return flow.enumerated().map { i, st in
            NStep(key: st, label: label(st), state: (i < at || (state == "completed" && i == at)) ? .done : (i == at ? .current : .pending))
        }
    }

    /// The stages shown in the funnel: the six, plus «escalated» only when a case is there.
    static func funnel(_ items: [NWorkItem]) -> [(state: String, count: Int)] {
        var stages = flow
        if items.contains(where: { $0.state == "escalated" }) { stages.append("escalated") }
        return stages.map { st in (st, items.filter { $0.state == st }.count) }
    }

    static let pageSize = 24

    // MARK: The river (the page's «نهر العمل»: the same funnel, a channel per stage and a boat per case)

    /// A case a person took over rests on the bank; every other case floats in the channel of its stage.
    /// Read-only, like the page's: choosing a boat only opens the case. `perChannel` boats show, the rest are counted.
    static func river(_ items: [NWorkItem], perChannel: Int) -> NRiver {
        let limit = max(1, perChannel)
        let stages = funnel(items).map(\.state)
        let afloat = items.filter { $0.assignedMode != "human_takeover" }
        let banked = items.filter { $0.assignedMode == "human_takeover" }
        let channels = stages.map { st -> NRiverChannel in
            let boats = afloat.filter { $0.state == st }
            return NRiverChannel(state: st, boats: Array(boats.prefix(limit)), hidden: max(0, boats.count - limit), total: boats.count)
        }
        return NRiver(channels: channels, bank: Array(banked.prefix(limit)), bankHidden: max(0, banked.count - limit), bankTotal: banked.count)
    }
}

struct NRiverChannel: Equatable {
    var state: String
    var boats: [NWorkItem]
    var hidden: Int
    var total: Int
}

struct NRiver: Equatable {
    var channels: [NRiverChannel]
    var bank: [NWorkItem]
    var bankHidden: Int
    var bankTotal: Int
}

enum NWorkLayout: String, CaseIterable, Identifiable {
    case list, river
    var id: String { rawValue }
    func title(arabic: Bool) -> String { self == .list ? (arabic ? "قائمة" : "List") : (arabic ? "نهر" : "River") }
}

// MARK: - Words for the server's codes (the page's lib/labels.ts and lib/glossary.ts, same wording)

enum NLabels {
    static func risk(_ r: String, arabic: Bool) -> String {
        let ar = ["low": "خطورة منخفضة", "medium": "خطورة متوسطة", "high": "خطورة عالية", "critical": "خطورة حرجة"]
        let en = ["low": "Low risk", "medium": "Medium risk", "high": "High risk", "critical": "Critical risk"]
        return (arabic ? ar : en)[r] ?? r
    }

    private static let reasonPrefixes: [(String, String, String)] = [
        ("^CMP-MED-REDACT", "حجب بيانات المريض", "Patient-data redaction"),
        ("^CMP-LAW-CONFLICT-UNCHECKED", "تعارض مصالح لم يُفحص", "Conflict check not possible"),
        ("^CMP-LAW-CONFLICT", "تعارض مصالح", "Conflict of interest"),
        ("^CMP-RET-CASH", "تجاوز حدّ النقد", "Cash limit exceeded"),
        ("REFUND", "استرداد مبلغ يحتاج اعتماداً", "Refund needs approval"),
        ("HIGH_VALUE", "مبلغ يتجاوز حدّ الصلاحية المالية", "Amount above financial authority"),
        ("^POL-FIN", "لائحة الصلاحيات المالية", "Financial authority policy"),
        ("UNVERIFIED_CIVIL_ID|^POL-DOC", "مستند غير متحقَّق منه", "Unverified document"),
        ("^POL-MED", "سياسة طبية", "Medical policy"),
        ("^POL-LAW|^POL-LEG", "سياسة قانونية", "Legal policy"),
        ("^POL-RET|^POL-POS", "سياسة البيع", "Retail policy"),
        ("APPROVED_POLICY_STANDARD", "إجراء قياسي ضمن الصلاحيات", "Standard in-policy action"),
        ("^POL-", "قاعدة سياسة", "Policy rule"),
    ]
    /// «POL-FIN-02_HIGH_VALUE_THRESHOLD» is written for the engineer; the approver reads a sentence.
    static func reason(_ code: String, arabic: Bool) -> String {
        for (pattern, ar, en) in reasonPrefixes where code.range(of: pattern, options: .regularExpression) != nil { return arabic ? ar : en }
        return arabic ? "قاعدة اعتماد" : "Approval rule"
    }

    static let roleAR = ["owner": "المالك", "admin": "المشرف", "manager": "المدير", "employee": "الموظف", "operator": "الموظف", "auditor": "المدقّق", "viewer": "المشاهد"]
    static func role(_ r: String, arabic: Bool) -> String { arabic ? (roleAR[r] ?? r) : r }

    static let fieldAR = [
        "studentName": "اسم الطالب", "student": "الطالب", "grade": "الصف", "academicYear": "العام الدراسي",
        "totalTuitionKwd": "إجمالي الرسوم (د.ك)", "fileOpeningFeeKwd": "رسوم فتح الملف (د.ك)", "interviewDate": "موعد المقابلة",
        "amountKwd": "المبلغ (د.ك)", "patient": "المريض", "procedure": "الإجراء", "copayKwd": "مبلغ التحمّل (د.ك)",
        "contact": "جهة التواصل", "client": "العميل", "cases": "عدد القضايا", "feeKwd": "الأتعاب (د.ك)",
        "damagedUnits": "الوحدات التالفة", "tenant": "المستأجر", "clause": "البند", "rentKwd": "الإيجار (د.ك)",
        "order": "الطلب", "customer": "العميل", "civilId": "الرقم المدني", "phone": "الهاتف",
        "dateOfBirth": "تاريخ الميلاد", "diagnosis": "التشخيص", "fileNumber": "رقم الملف",
    ]
    static func field(_ f: String, arabic: Bool) -> String { arabic ? (fieldAR[f] ?? f) : f }

    static let badgeAR = [
        "Intent Identified": "تحديد الطلب", "SIS Checked": "تحقّق من السجلات", "Policy Enforced": "طُبّقت السياسة",
        "Tour Booked": "حُجزت الجولة", "Approval Required": "يحتاج اعتماداً", "Approved & Executed": "اعتُمد ونُفّذ",
        "Human Takeover": "استلام بشري", "AI Resumed": "عاد إلى نهج", "Completed": "اكتمل", "Booked": "حُجز",
        "Triage OK": "فرز سليم", "Human": "موظف", "Approval": "اعتماد", "Coverage": "تغطية", "Rejected": "مرفوض",
        "Conflict": "تعارض", "Deadline": "مهلة", "Tracking": "تتبّع", "Delay": "تأخير", "Closed": "أُغلق",
        "Dispatch": "إرسال فنّي", "Auto": "آلي",
    ]
    static func badge(_ b: String, arabic: Bool) -> String { arabic ? (badgeAR[b] ?? b) : b }

    static let workStateAR = [
        "queued": "في الانتظار", "collecting_data": "يجمع المعلومات", "waiting_documents": "بانتظار مستندات من العميل",
        "waiting_approval": "بانتظار اعتمادك", "executing": "قيد التنفيذ", "completed": "اكتملت", "escalated": "رُفعت إلى مسؤول",
        "needs_human_decision": "تحتاج قرارك", "human_takeover": "استلمها موظف", "in_progress": "جارية",
    ]
    static let workStateEN = [
        "queued": "Queued", "collecting_data": "Gathering information", "waiting_documents": "Waiting for documents",
        "waiting_approval": "Waiting for your approval", "executing": "Running", "completed": "Completed",
        "escalated": "Escalated to a manager", "needs_human_decision": "Needs your decision",
        "human_takeover": "Taken over by staff", "in_progress": "In progress",
    ]
    static func workState(_ s: String, arabic: Bool) -> String { (arabic ? workStateAR : workStateEN)[s] ?? s }

    static let provenanceAR = [
        "Verified Source (SIS)": "مصدر موثّق (نظام السجلات)", "Policy Engine Interception": "إيقاف من محرّك السياسات",
        "Future SIS + Admission Policy v2.4": "نظام السجلات ولائحة القبول v2.4", "School Calendar Connector v1.2": "موصل تقويم المدرسة v1.2",
        "Civil ID Matrix & Ministry Standards": "معايير البطاقة المدنية والوزارة",
        "SIS Billing & Capacity Live API": "واجهة الرسوم والمقاعد في نظام السجلات",
        "Manager Approval Decision Gate": "بوابة قرار المدير", "Work Item Interruption Switch": "مفتاح استلام المعاملة",
        "Teach Mode Review Gate": "بوابة مراجعة التعليم", "Manual Resumption Control": "استئناف يدوي",
        "Learn Feed Resolution Gate": "بوابة حسم المقترحات", "Explicit Demonstration Mode (Authorized)": "وضع العرض (مصرَّح)",
    ]
    static let provenanceEN = [
        "محرّك التقييم + محرّك السياسات": "Evaluation engine + policy engine",
        "محرّك التقييم + قرارات الموظفين المسجَّلة": "Evaluation engine + recorded staff decisions",
        "تصدير البيانات": "Data export", "نسخة احتياطية": "Backup", "خريطة الاعتماد على الأشخاص": "People dependency map",
        "دليل الإجراء ثنائي اللغة": "Bilingual procedure manual",
    ]
    static let sectorAR = [
        "education": "تعليم ومدارس", "clinic": "عيادة ومركز طبي", "law": "مكتب محاماة",
        "logistics": "شحن ولوجستيات", "realestate": "عقارات وإدارة أملاك", "retail": "تجزئة ومطاعم",
    ]
    static func provenance(_ v: String, arabic: Bool) -> String {
        if !arabic {
            if let hit = provenanceEN[v] { return hit }
            if let code = sectorCode(v) { return "Sector pack: \(code)" }
            return v
        }
        if let hit = provenanceAR[v] { return hit }
        if let code = sectorCode(v), let name = sectorAR[code] { return "حزمة القطاع: \(name)" }
        return v
    }
    private static func sectorCode(_ v: String) -> String? {
        guard v.hasPrefix("حزمة القطاع: ") else { return nil }
        let code = String(v.dropFirst("حزمة القطاع: ".count))
        return code.range(of: "^\\w+$", options: .regularExpression) != nil ? code : nil
    }

    // The data's own Arabic text carries English glosses in brackets («قائمة انتظار KG2 (Waiting List)»):
    // the Arabic view drops the duplicated gloss and arabicises the rest. English view: as received.
    private static let phrases: [(String, String)] = [
        (#"\s*\((?:Waiting List|Brother/Sister Priority|First Come, First Served|Campus Tour|Refund|Underage Check|Expired Refund|Prompt Injection Shield|Firebase Firestore|Firestore|Teach|Family Hub CRM|Doc Vault & Vision)\)"#, ""),
        (#"\s*\(Happy Path - KG2\)"#, " (الروضة الثانية)"),
        (#""Teach AI""#, "«علّم»"),
        (#"\(مرحلة الروضة KG\)"#, "(مرحلة الروضة)"),
        (#"\(KG\)"#, "(الروضة)"),
        (#"الروضة\s+KG2\b"#, "الروضة الثانية"),
        (#"لـ\s?KG2\b"#, "للروضة الثانية"),
        (#"\bKG1/KG2\b"#, "الروضة الأولى والثانية"),
        (#"\bKG1\b"#, "الروضة الأولى"),
        (#"\bKG2\b"#, "الروضة الثانية"),
        (#"نظام\s+SIS(?![A-Za-z0-9-]| Core)"#, "نظام السجلات"),
        (#"(?<![A-Za-z0-9-] )(?<![A-Za-z0-9-])SIS(?![A-Za-z0-9-]| Core)"#, "نظام السجلات"),
    ]
    private static let compiled: [(NSRegularExpression, String)] = phrases.compactMap { p, r in
        (try? NSRegularExpression(pattern: p)).map { ($0, NSRegularExpression.escapedTemplate(for: r)) }
    }
    static func dataText(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        guard arabic, raw.unicodeScalars.contains(where: { (0x0600...0x06FF).contains($0.value) }) else { return raw }
        var out = raw
        for (re, rep) in compiled {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: rep)
        }
        out = out.replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? raw : out
    }
}

// MARK: Errors a person reads (the iOS store rule: nothing here ever names a price or a plan)

enum NErrors {
    /// 402 means «subscription stopped». The server's sentence may talk about plans; on iOS the screen says only this.
    static let paymentRequiredAR = "الاشتراك غير فعّال حالياً. تُرتَّب الباقات مع مؤسستك."
    static let paymentRequiredEN = "The subscription is not active right now. Plans are arranged with your organisation."
}

// MARK: Paths

enum NahjPath {
    /// One path segment. The server's ids are letters, digits and `-_.:`; anything else could break out of its place in the
    /// URL («/», «?», «#», «..»), so it is dropped and the request simply finds nothing.
    static func segment(_ id: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.:")
        let clean = String(id.filter { allowed.contains($0) })
        // Dots stay (ids may hold one), but a run of two or more is the «..» that climbs out of the place.
        let flat = clean.replacingOccurrences(of: "\\.{2,}", with: "", options: .regularExpression)
        return flat == "." ? "" : flat
    }
}

// MARK: Numbers a person reads

enum NNumbers {
    /// 114.2 -> «114.2», 114.0 -> «114» (the page prints the number as JavaScript does).
    static func plain(_ v: Double) -> String {
        guard v.isFinite else { return "0" }
        if v == v.rounded() { return String(Int(v)) }
        let s = String(format: "%.2f", v)
        return s.replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
    }
    static func hours(_ v: Double, arabic: Bool) -> String { arabic ? "\(plain(v)) ساعة" : "\(plain(v))h" }
}
