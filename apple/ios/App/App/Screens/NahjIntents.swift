import AppIntents
import SwiftUI
import WidgetKit

// MARK: - App Intents: Siri, the Shortcuts app, Spotlight, the Action button and the Focus filter
//
// The rule: an approval is never decided from outside the app. Every approval intent here OPENS the native
// approval sheet (evidence, risk, the reason field, the confirmation), through the same path as a Spotlight result
// or a notification button. Read-only intents show a silent card (no dialog, so nothing is ever spoken).

enum NahjIntentsSupport {
    static func refreshShortcutParameters() { NahjAppShortcuts.updateAppShortcutParameters() }
    static func briefing() -> NahjBriefing? { NahjShared.readBriefing() }
    static var arabic: Bool { briefing()?.arabic ?? NahjShared.deviceIsArabic }
}

// MARK: Sections

enum NahjSectionOption: String, AppEnum {
    case today, learn, work, skills, practice, control, audit, analytics, connections, people, sectors

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "قسم في نهج"
    static let caseDisplayRepresentations: [NahjSectionOption: DisplayRepresentation] = [
        .today: DisplayRepresentation(title: "اليوم", image: .init(systemName: "sun.max")),
        .learn: DisplayRepresentation(title: "يتعلّم", image: .init(systemName: "waveform.path")),
        .work: DisplayRepresentation(title: "العمل", image: .init(systemName: "point.3.connected.trianglepath.dotted")),
        .skills: DisplayRepresentation(title: "المهارات", image: .init(systemName: "graduationcap")),
        .practice: DisplayRepresentation(title: "التدريب", image: .init(systemName: "figure.run")),
        .control: DisplayRepresentation(title: "التحكم", image: .init(systemName: "slider.horizontal.3")),
        .audit: DisplayRepresentation(title: "السجل", image: .init(systemName: "list.bullet.rectangle")),
        .analytics: DisplayRepresentation(title: "التحليلات", image: .init(systemName: "chart.bar")),
        .connections: DisplayRepresentation(title: "الاتصالات", image: .init(systemName: "link")),
        .people: DisplayRepresentation(title: "الفريق", image: .init(systemName: "person.2")),
        .sectors: DisplayRepresentation(title: "القطاعات", image: .init(systemName: "building.2")),
    ]

    var section: NahjSection { NahjSection(rawValue: rawValue) ?? .today }
}

struct OpenNahjSectionIntent: AppIntent {
    static let title: LocalizedStringResource = "افتح قسماً في نهج"
    static let description: IntentDescription? = IntentDescription("يفتح نهج على القسم المطلوب إن كان من أقسام دورك، وإلا على «اليوم».")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "القسم", default: .today)
    var section: NahjSectionOption

    static var parameterSummary: some ParameterSummary { Summary("افتح \(\.$section)") }

    init() {}
    init(section: NahjSectionOption) { self.section = section }

    func perform() async throws -> some IntentResult {
        let target = section.section
        await MainActor.run { NahjCompanion.shared.open(section: target) }
        return .result()
    }
}

// MARK: Approval requests (open only)

struct NahjApprovalEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "طلب اعتماد"
    static let defaultQuery = NahjApprovalQuery()

    /// The server's id: stable across launches and devices.
    let id: String
    let kind: String
    let risk: Int

    var displayRepresentation: DisplayRepresentation {
        let ar = NahjIntentsSupport.arabic
        return DisplayRepresentation(title: "\(kind)", subtitle: "\(NahjApprovalWords.risk(risk, arabic: ar))",
                                     image: .init(systemName: risk >= 2 ? "exclamationmark.triangle" : "checkmark.shield"))
    }

    static func all() -> [NahjApprovalEntity] {
        let b = NahjIntentsSupport.briefing()
        let ar = b?.arabic ?? true
        return (b?.approvals ?? []).map { NahjApprovalEntity(id: $0.id, kind: NahjApprovalWords.kind($0, arabic: ar), risk: $0.risk) }
    }
}

struct NahjApprovalQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [NahjApprovalEntity] {
        let all = NahjApprovalEntity.all()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }
    func suggestedEntities() async throws -> [NahjApprovalEntity] { NahjApprovalEntity.all() }
}

struct ReviewNahjApprovalIntent: AppIntent {
    static let title: LocalizedStringResource = "راجع طلب اعتماد"
    static let description: IntentDescription? = IntentDescription("يفتح ورقة الطلب في نهج بأدلته ومستوى خطورته. القرار يُتخذ هناك فقط، لا من الاختصار.")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    /// Optional: a Shortcuts tile with no request chosen opens the most urgent one (still only its sheet).
    @Parameter(title: "الطلب")
    var approval: NahjApprovalEntity?

    static var parameterSummary: some ParameterSummary { Summary("راجع \(\.$approval)") }

    init() {}

    func perform() async throws -> some IntentResult {
        let id = approval?.id ?? NahjIntentsSupport.briefing()?.approvals.first?.id
        await MainActor.run {
            if let id { NahjCompanion.shared.review(approval: id) } else { NahjCompanion.shared.open(section: .today) }
        }
        return .result()
    }
}

struct ReviewNextNahjApprovalIntent: AppIntent {
    static let title: LocalizedStringResource = "راجع الطلب الأهم"
    static let description: IntentDescription? = IntentDescription("يفتح أعلى الطلبات خطورة وأقدمها في ورقة الاعتماد. بلا طلب ينتظر: يفتح «اليوم».")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    init() {}

    func perform() async throws -> some IntentResult {
        let first = NahjIntentsSupport.briefing()?.approvals.first?.id
        await MainActor.run {
            if let first { NahjCompanion.shared.review(approval: first) } else { NahjCompanion.shared.open(section: .today) }
        }
        return .result()
    }
}

// MARK: «ما الذي ينتظرني؟»: a silent card, no speech, no app launch, no decision buttons

struct NahjWaitingIntent: AppIntent {
    static let title: LocalizedStringResource = "ما الذي ينتظرني في نهج"
    static let description: IntentDescription? = IntentDescription("يعرض عدد طلبات الاعتماد التي تنتظرك وأهمها، دون أن يفتح التطبيق ودون أي قرار.")
    /// The card names kinds of actions: only after the device is unlocked.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult & ShowsSnippetView {
        let b = NahjIntentsSupport.briefing()
        return .result(view: NahjWaitingCard(briefing: b, arabic: b?.arabic ?? NahjShared.deviceIsArabic, now: Date()))
    }
}

struct NahjWaitingCard: View {
    let briefing: NahjBriefing?
    let arabic: Bool
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(NahjPalette.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(arabic ? "نهج" : "NAHJ").font(.caption.weight(.semibold)).foregroundStyle(NahjPalette.tint)
                    Text(briefing == nil ? (arabic ? "افتح نهج وسجّل دخولك أولاً" : "Open NAHJ and sign in first")
                         : NahjApprovalWords.waiting(briefing?.approvals.count ?? 0, arabic: arabic))
                        .font(.headline).foregroundStyle(.white)
                }
            }
            ForEach((briefing?.approvals ?? []).prefix(3)) { ref in
                HStack(spacing: 8) {
                    Circle().fill(ref.risk >= 2 ? Color.orange : NahjPalette.tint).frame(width: 8, height: 8)
                    Text(NahjApprovalWords.kind(ref, arabic: arabic)).font(.subheadline).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(NahjApprovalWords.age(since: ref.requestedAt, now: now, arabic: arabic) ?? "")
                        .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75))
                }
            }
            if let b = briefing, !b.approvals.isEmpty {
                Text(arabic ? "القرار من ورقة الطلب داخل نهج فقط." : "Decide only from the request sheet in NAHJ.")
                    .font(.caption2).foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(16)
        .background(NahjPalette.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
    }
}

// MARK: Focus filter (Settings ▸ Focus ▸ Focus filters ▸ نهج)

/// Work Focus: approvals stay on the Lock Screen and in the widget. Personal / Sleep: hide them until the Focus ends.
struct NahjFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "نهج في وضع التركيز"
    static let description: IntentDescription? = IntentDescription("اختر هل تظهر طلبات الاعتماد على شاشة القفل وفي ودجت الاعتمادات أثناء هذا التركيز (مثلاً: تظهر في «العمل» وتختفي في «شخصي»).")

    @Parameter(title: "طلبات الاعتماد على شاشة القفل والودجت", default: true)
    var showApprovals: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: showApprovals ? "الطلبات ظاهرة" : "الطلبات مخفية",
                              subtitle: showApprovals ? "شاشة القفل والودجت كالمعتاد" : "لا نشاط حي ولا تفاصيل في الودجت")
    }

    init() {}

    func perform() async throws -> some IntentResult {
        let show = showApprovals
        NahjShared.writeFocus(NahjFocusState(showApprovals: show))
        WidgetCenter.shared.reloadAllTimelines()
        // Hiding takes effect at once; showing again brings the Live Activity back the next time the app reads «اليوم».
        if !show { await MainActor.run { NahjLive.end() } }
        return .result()
    }
}

// MARK: Shortcuts
//
// The phrases here are the development-language (English) keys; their Arabic forms live in
// ar.lproj/AppShortcuts.strings (keys must match these exactly, `${param}` included).

struct NahjAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NahjWaitingIntent(), phrases: [
            "What needs me in \(.applicationName)",
            "Approval requests in \(.applicationName)",
        ], shortTitle: "ما ينتظرني", systemImageName: "checkmark.seal")
        AppShortcut(intent: ReviewNextNahjApprovalIntent(), phrases: [
            "Review the next approval in \(.applicationName)",
        ], shortTitle: "راجع الطلب الأهم", systemImageName: "exclamationmark.shield")
        AppShortcut(intent: ReviewNahjApprovalIntent(), phrases: [
            "Review \(\.$approval) in \(.applicationName)",
        ], shortTitle: "راجع طلباً", systemImageName: "doc.text.magnifyingglass")
        AppShortcut(intent: OpenNahjSectionIntent(), phrases: [
            "Open \(\.$section) in \(.applicationName)",
            "Open \(.applicationName)",
        ], shortTitle: "افتح قسماً", systemImageName: "square.grid.2x2")
    }
    static let shortcutTileColor: ShortcutTileColor = .teal
}
