import SwiftUI

// MARK: - Read-mostly native sections: المهارات، التدرّب، الحوكمة، السجل، الأثر، الربط، الأشخاص، النشاط
//
// Each one shows what the server already answers (GET only) in a native list, and keeps the page one tap away
// («افتح في الويب») for everything that edits. The only write here is the emergency pause on the control screen.
// The server judges every role; a button the account may not use simply answers 403 in words.

@MainActor
final class NahjMoreModel: ObservableObject {
    let resource = KitResource<NJSON>()
    let read: NMoreRead
    private var native: NahjNative { NahjNative.shared }

    init(_ read: NMoreRead) { self.read = read }

    func load(force: Bool = false) async {
        guard native.isSignedIn else { return }
        let parts = read.parts
        await resource.load(key: "more." + read.key, store: native.store, force: force) { [native] in
            var merged: [String: NJSON] = [:]
            for part in parts { merged[part.name] = try await native.api.get(part.path) as NJSON }
            return .object(merged)
        }
    }
}

/// The frame every one of these screens shares: sign-in guard, loading / error / stale states, refresh, «open on web».
struct NahjReadScaffold<Content: View>: View {
    let title: String
    let read: NMoreRead
    @ViewBuilder var content: (NJSON) -> Content

    @ObservedObject private var native = NahjNative.shared
    @EnvironmentObject private var actions: NahjHostActions
    @StateObject private var model: NahjMoreModel
    @Environment(\.scenePhase) private var scenePhase

    init(title: String, read: NMoreRead, @ViewBuilder content: @escaping (NJSON) -> Content) {
        self.title = title; self.read = read; self.content = content
        _model = StateObject(wrappedValue: NahjMoreModel(read))
    }

    private var ar: Bool { native.arabic }

    var body: some View {
        NahjStack {
            Group {
                if !native.settled { KitSkeletonList(rows: 4) }
                else if !native.isSignedIn { NahjSignedOut(arabic: ar) }
                else {
                    KitResourceView(resource: model.resource, retry: { Task { await model.load(force: true) } }) { json in
                        content(json)
                    }
                }
            }
            .kitBackdrop()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                NahjMenu(arabic: ar, refresh: native.isSignedIn ? { Task { await model.load(force: true) } } : nil,
                         openWeb: { actions.showPage() })
            }
        }
        .task(id: native.account) { await model.load() }
        .onAppear { Task { await model.load(force: true) } }
        .onChange(of: scenePhase) { phase in if phase == .active { Task { await model.load(force: true) } } }
        .onReceive(NotificationCenter.default.publisher(for: .nahjReturnedFromPage)) { _ in Task { await model.load(force: true) } }
        .onReceive(NotificationCenter.default.publisher(for: .nahjDataChanged)) { _ in Task { await model.load(force: true) } }
    }
}

// MARK: - Shared pieces

private struct NahjPage<Content: View>: View {
    var refresh: () async -> Void = {}
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) { content() }
                .padding(KitTheme.Space.l)
                .nahjReadable(720)
        }
    }
}

/// The tiles stack in one column at accessibility sizes.
private struct NahjStatGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var content: () -> Content
    var body: some View {
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            content()
        }
    }
}

private struct NahjPill: View {
    let text: String
    var tint: Color = KitTheme.accent
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(tint.opacity(0.14)))
    }
}

private struct NahjRow<Trailing: View>: View {
    let symbol: String
    var tint: Color = KitTheme.accent
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                .frame(width: 30, height: 30).background(Circle().fill(tint.opacity(0.14))).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            trailing()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

@MainActor private func riskTint(_ r: String?) -> Color { NLabels.riskTint(r ?? "low") }

/// A short bar of a share: drawn, with its number beside it (no colour-only meaning).
private struct NahjBar: View {
    let label: String
    let value: Int
    let total: Int
    var tint: Color = KitTheme.accent
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(label).font(.footnote); Spacer(); Text("\(value)").font(.footnote.monospacedDigit().weight(.semibold)) }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(KitTheme.separator.opacity(0.5))
                    Capsule().fill(tint).frame(width: max(value > 0 ? 6 : 0, g.size.width * CGFloat(total > 0 ? Double(value) / Double(total) : 0)))
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NahjOpenWeb: View {
    @EnvironmentObject private var actions: NahjHostActions
    let ar: Bool
    let title: String
    var body: some View {
        NahjSecondaryButton(title: title, symbol: "safari") { KitHaptics.select(); actions.showPage() }
    }
}

// MARK: - المهارات (GET /api/skills)

struct NahjSkillRoute: Hashable { let id: String }

struct NahjSkillsScreen: View {
    @ObservedObject private var native = NahjNative.shared
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("المهارات", "Skills"), read: .skills) { json in
            let skills = json["skills"]["skills"].array
            if skills.isEmpty {
                KitEmptyView(symbol: "brain", title: say("لا مهارات بعد", "No skills yet"),
                             message: say("تظهر هنا المهارات التي يتعلّمها نهج من عملكم.", "The skills Nahj learns from your work appear here."))
            } else {
                NahjPage {
                    NahjStatGrid {
                        NahjStat(value: "\(skills.count)", label: say("مهارة", "SKILLS"), symbol: "brain")
                        NahjStat(value: "\(skills.filter { $0["status"].string == "active" }.count)", label: say("فعّالة", "ACTIVE"), symbol: "bolt.fill", tint: KitTheme.success)
                        NahjStat(value: "\(skills.filter { $0["killSwitchActive"].bool == true || $0["status"].string == "paused" }.count)", label: say("موقوفة", "PAUSED"), symbol: "pause.circle", tint: KitTheme.warning)
                    }
                    VStack(spacing: 10) {
                        ForEach(skills, id: \.self) { s in
                            NavigationLink(value: NahjSkillRoute(id: s["id"].string ?? "")) { skillRow(s) }.buttonStyle(KitPress())
                        }
                    }
                }
                .navigationDestination(for: NahjSkillRoute.self) { route in
                    if let s = skills.first(where: { $0["id"].string == route.id }) {
                        skillDetail(s).navigationTitle(s.text("name", "nameEn", arabic: ar)).navigationBarTitleDisplayMode(.inline)
                    } else {
                        KitEmptyView(symbol: "tray", title: say("لم تعد هذه المهارة موجودة", "This skill is no longer there"))
                    }
                }
            }
        }
    }

    private func skillRow(_ s: NJSON) -> some View {
        let paused = s["killSwitchActive"].bool == true
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(NLabels.dataText(s.text("name", "nameEn", arabic: ar), arabic: ar)).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                Text([NLabels.dataText(s["department"].string, arabic: ar), NLabels.dataText(s["ownerName"].string, arabic: ar)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary)
                HStack(spacing: 6) {
                    NahjPill(text: NMore.level(s["autonomyLevel"].int))
                    NahjPill(text: paused ? say("موقوفة", "Paused") : NMore.skillStatus(s["status"].string, arabic: ar), tint: paused ? KitTheme.warning : KitTheme.success)
                    NahjPill(text: say("موثوقية", "Reliability") + " " + NMore.percent(s["reliabilityScore"].double), tint: KitTheme.info)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: ar ? "chevron.left" : "chevron.right").font(.footnote).foregroundStyle(KitTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard(padding: KitTheme.Space.m)
        .accessibilityElement(children: .combine)
    }

    private func skillDetail(_ s: NJSON) -> some View {
        let steps = s["steps"].array
        return NahjPage {
            Text(NLabels.dataText(s["purpose"].string, arabic: ar)).font(.body).foregroundStyle(KitTheme.textPrimary)
            NahjStatGrid {
                NahjStat(value: "\(s["usageCount"].int ?? 0)", label: say("تشغيل", "RUNS"), symbol: "play.circle")
                NahjStat(value: NMore.percent(s["successRate"].double), label: say("نجاح", "SUCCESS"), symbol: "checkmark.seal", tint: KitTheme.success)
                NahjStat(value: NMore.percent(s["humanTakeoverRate"].double), label: say("تدخّل بشري", "HUMAN TAKEOVER"), symbol: "hand.raised", tint: KitTheme.warning)
                NahjStat(value: NNumbers.hours(s["hoursSavedTotal"].double ?? 0, arabic: ar), label: say("وقت موفَّر", "TIME SAVED"), symbol: "clock", tint: KitTheme.success)
            }
            VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                NahjSectionTitle(title: say("الخطوات", "Steps"), meta: "\(steps.count)", symbol: "list.number")
                ForEach(Array(steps.enumerated()), id: \.offset) { i, st in
                    NahjRow(symbol: st["isAutomated"].bool == true ? "gearshape.2" : "person",
                            tint: st["isAutomated"].bool == true ? KitTheme.accent : KitTheme.info,
                            title: "\(i + 1). " + NLabels.dataText(st.text("title", "titleEn", arabic: ar), arabic: ar),
                            subtitle: NLabels.dataText(st.text("description", "descriptionEn", arabic: ar), arabic: ar)) { EmptyView() }
                }
            }
            .kitCard()
            NahjOpenWeb(ar: ar, title: say("افتح في الويب للتعديل أو الترقية", "Open on the web to edit or promote"))
        }
    }
}

// MARK: - التدرّب (GET /api/practice)

struct NahjPracticeScreen: View {
    @ObservedObject private var native = NahjNative.shared
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("التدرّب", "Practice"), read: .practice) { json in
            let cases = json["practice"]["testCases"].array
            let shadow = json["practice"]["shadowComparisons"].array
            if cases.isEmpty && shadow.isEmpty {
                KitEmptyView(symbol: "book", title: say("لا تدرّب بعد", "No practice yet"),
                             message: say("حالات الاختبار ومقارنات الظل تظهر هنا بعد أول تشغيل.", "Test cases and shadow comparisons appear after the first run."))
            } else {
                let passed = cases.filter { $0["resultStatus"].string == $0["expectedStatus"].string && $0["resultStatus"].string != nil }.count
                let matched = shadow.filter { $0["matched"].bool == true }.count
                NahjPage {
                    NahjStatGrid {
                        NahjStat(value: "\(passed)/\(cases.count)", label: say("حالات ناجحة", "CASES PASSED"), symbol: "checkmark.circle", tint: KitTheme.success)
                        NahjStat(value: "\(matched)/\(shadow.count)", label: say("تطابق الظل", "SHADOW MATCH"), symbol: "person.2.wave.2", tint: KitTheme.info)
                    }
                    VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                        NahjSectionTitle(title: say("حالات الاختبار", "Test cases"), meta: "\(cases.count)", symbol: "checklist")
                        ForEach(cases, id: \.self) { c in
                            let ok = c["resultStatus"].string == c["expectedStatus"].string
                            let ran = c["resultStatus"].string != nil
                            NahjRow(symbol: !ran ? "circle.dotted" : ok ? "checkmark.circle.fill" : "xmark.octagon.fill",
                                    tint: !ran ? KitTheme.textSecondary : ok ? KitTheme.success : KitTheme.danger,
                                    title: NLabels.dataText(c["name"].string, arabic: ar),
                                    subtitle: NLabels.dataText(c["discrepancy"].string ?? c["scenario"].string, arabic: ar)) {
                                NahjPill(text: !ran ? say("لم تُشغَّل", "Not run") : ok ? say("نجحت", "Passed") : say("فشلت", "Failed"),
                                         tint: !ran ? KitTheme.textSecondary : ok ? KitTheme.success : KitTheme.danger)
                            }
                        }
                    }
                    .kitCard()
                    if !shadow.isEmpty {
                        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                            NahjSectionTitle(title: say("مقارنات الظل", "Shadow comparisons"), meta: "\(shadow.count)", symbol: "rectangle.on.rectangle")
                            ForEach(shadow, id: \.self) { c in
                                let drift = c["driftDetected"].bool == true
                                NahjRow(symbol: c["matched"].bool == true ? "equal.circle.fill" : "arrow.triangle.branch",
                                        tint: drift ? KitTheme.warning : c["matched"].bool == true ? KitTheme.success : KitTheme.info,
                                        title: NLabels.dataText(c["caseTitle"].string, arabic: ar),
                                        subtitle: say("الإنسان: ", "Human: ") + NLabels.dataText(c["humanAction"].string, arabic: ar) + "\n" + say("نهج: ", "Nahj: ") + NLabels.dataText(c["aiAction"].string, arabic: ar)) {
                                    if drift { NahjPill(text: say("انحراف", "Drift"), tint: KitTheme.warning) }
                                }
                            }
                        }
                        .kitCard()
                    }
                    NahjOpenWeb(ar: ar, title: say("افتح في الويب لتشغيل التدرّب", "Open on the web to run practice"))
                }
            }
        }
    }
}

// MARK: - الحوكمة (GET /api/governance, /api/autopilot/status; POST emergency-pause / resume)

@MainActor
final class NahjPauseModel: ObservableObject {
    @Published var busy = false
    @Published var failure: String?
    private var native: NahjNative { NahjNative.shared }

    /// POST /api/autopilot/emergency-pause or /resume: the server needs a reason of 3 characters or more.
    func submit(resume: Bool, reason: String) async -> Bool {
        guard !busy else { return false }            // a second tap while the first is on its way does nothing
        guard NMore.validReason(reason) else {
            failure = NLang.pick("اكتب سبباً من ثلاثة أحرف على الأقل.", "Write a reason of at least three characters.", arabic: native.arabic)
            return false
        }
        failure = nil
        busy = true
        defer { busy = false }
        do {
            try await native.api.sendIgnoringBody("POST", resume ? "/api/autopilot/resume" : "/api/autopilot/emergency-pause", json: NMore.pauseBody(reason: reason))
            KitHaptics.success()
            native.dataChanged()
            return true
        } catch let error as KitError {
            failure = NahjCopy.message(error, arabic: native.arabic)
            KitHaptics.error()
        } catch { failure = KitError.server(0, nil).message }
        return false
    }
}

struct NahjControlScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @StateObject private var pause = NahjPauseModel()
    @State private var asking: Bool?          // true = resume, false = pause
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }
    private var canPause: Bool { ["owner", "admin", "manager"].contains(native.role ?? "") }

    var body: some View {
        NahjReadScaffold(title: say("الحوكمة", "Control"), read: .control) { json in
            let gov = json["governance"]["governance"]
            let paused = json["autopilot"]["pause"]["active"].bool == true
            let policies = json["governance"]["policies"].array
            let autopilot = json["autopilot"]["autopilotSkills"].array
            let risk = gov["riskDistribution"]
            let riskTotal = risk["total"].int ?? 0
            NahjPage {
                pauseCard(paused: paused, pause: json["autopilot"]["pause"], count: autopilot.count)
                NahjStatGrid {
                    NahjStat(value: "\(gov["policiesActive"].int ?? 0)", label: say("سياسات سارية", "ACTIVE POLICIES"), symbol: "doc.text", tint: KitTheme.info)
                    NahjStat(value: "\(gov["approvalsPending"].int ?? 0)", label: say("موافقات معلّقة", "PENDING APPROVALS"), symbol: "checkmark.shield", tint: (gov["approvalsPending"].int ?? 0) > 0 ? KitTheme.warning : KitTheme.success)
                    NahjStat(value: "\(gov["interceptedActions"].int ?? 0)", label: say("إجراءات اعتُرضت", "INTERCEPTED"), symbol: "hand.raised.fill", tint: KitTheme.warning)
                    NahjStat(value: "\(gov["unapprovedHighRiskActions"].int ?? 0)", label: say("عالية الخطورة بلا موافقة", "HIGH-RISK UNAPPROVED"), symbol: "exclamationmark.shield", tint: (gov["unapprovedHighRiskActions"].int ?? 0) > 0 ? KitTheme.danger : KitTheme.success)
                }
                if riskTotal > 0 {
                    VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                        NahjSectionTitle(title: say("توزيع الخطورة", "Risk distribution"), meta: "\(riskTotal)", symbol: "chart.bar.xaxis")
                        NahjBar(label: NMore.risk("low", arabic: ar), value: risk["low"].int ?? 0, total: riskTotal, tint: KitTheme.success)
                        NahjBar(label: NMore.risk("medium", arabic: ar), value: risk["medium"].int ?? 0, total: riskTotal, tint: KitTheme.warning)
                        NahjBar(label: NMore.risk("high", arabic: ar), value: risk["high"].int ?? 0, total: riskTotal, tint: KitTheme.danger)
                        NahjBar(label: NMore.risk("critical", arabic: ar), value: risk["critical"].int ?? 0, total: riskTotal, tint: KitTheme.danger)
                    }
                    .kitCard()
                }
                VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                    NahjSectionTitle(title: say("السياسات", "Policies"), meta: "\(policies.count)", symbol: "doc.text")
                    if policies.isEmpty { Text(say("لا سياسات بعد.", "No policies yet.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                    ForEach(policies, id: \.self) { p in
                        NahjRow(symbol: "doc.plaintext", tint: riskTint(p["riskLevel"].string),
                                title: NLabels.dataText(p.text("title", "titleEn", arabic: ar), arabic: ar),
                                subtitle: NLabels.dataText(p["summary"].string, arabic: ar)) {
                            VStack(alignment: .trailing, spacing: 4) {
                                NahjPill(text: NMore.risk(p["riskLevel"].string, arabic: ar), tint: riskTint(p["riskLevel"].string))
                                Text("v\(p["version"].int ?? 1)").font(.caption2.monospacedDigit()).foregroundStyle(KitTheme.textSecondary)
                            }
                        }
                    }
                }
                .kitCard()
                NahjOpenWeb(ar: ar, title: say("افتح في الويب للتفاصيل الكاملة", "Open on the web for the full detail"))
            }
        }
        .sheet(item: Binding(get: { asking.map(NahjPauseAsk.init) }, set: { asking = $0?.resume })) { ask in
            NahjPauseSheet(resume: ask.resume, model: pause)
                .environment(\.layoutDirection, ar ? .rightToLeft : .leftToRight)
                .environment(\.locale, KitConfig.locale(english: !ar))
        }
    }

    private func pauseCard(paused: Bool, pause info: NJSON, count: Int) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack(spacing: 10) {
                Image(systemName: paused ? "pause.circle.fill" : "bolt.shield.fill")
                    .font(.title2).foregroundStyle(paused ? KitTheme.danger : KitTheme.success).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(paused ? say("الإيقاف الطارئ مفعّل", "Emergency pause is on") : say("الطيار الآلي يعمل", "Autopilot is running")).font(KitTheme.headline())
                    Text(paused ? NLabels.dataText(info["reason"].string, arabic: ar)
                                : say("\(count) مهارة تنفيذ تعمل بلا مراجعة لكل خطوة.", "\(count) execution skills are running."))
                        .font(.footnote).foregroundStyle(KitTheme.textSecondary)
                }
            }
            if canPause && (paused || count > 0) {
                NahjPrimaryButton(title: paused ? say("استئناف الطيار الآلي", "Resume autopilot") : say("إيقاف طارئ", "Emergency pause"),
                                  symbol: paused ? "play.fill" : "stop.fill", tone: paused ? KitTheme.brand : KitTheme.danger) {
                    KitHaptics.select()
                    pause.failure = nil
                    asking = paused
                }
            }
        }
        .kitCard()
    }
}

private struct NahjPauseAsk: Identifiable { let resume: Bool; var id: Bool { resume } }

private struct NahjPauseSheet: View {
    let resume: Bool
    @ObservedObject var model: NahjPauseModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var native = NahjNative.shared
    @State private var reason = ""
    @FocusState private var focused: Bool
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                Text(resume ? say("يستأنف هذا ما أوقفه الإيقاف الطارئ وحده.", "This resumes only what the emergency pause stopped.")
                            : say("يوقف هذا كل مهارات التنفيذ فوراً. يُسجَّل في السجل باسمك.", "This stops every execution skill at once. It is logged under your name."))
                    .font(.subheadline).foregroundStyle(KitTheme.textSecondary)
                TextField(say("السبب (مطلوب)", "Reason (required)"), text: $reason, axis: .vertical)
                    .lineLimit(2...5).focused($focused)
                    .padding(12)
                    .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
                if let f = model.failure { NahjBanner(message: f) }
                NahjPrimaryButton(title: resume ? say("استأنف", "Resume") : say("أوقف الآن", "Pause now"), symbol: resume ? "play.fill" : "stop.fill",
                                  busy: model.busy, disabled: !NMore.validReason(reason), tone: resume ? KitTheme.brand : KitTheme.danger) {
                    Task { if await model.submit(resume: resume, reason: reason) { dismiss() } }
                }
                Spacer()
            }
            .padding(KitTheme.Space.l)
            .navigationTitle(resume ? say("استئناف", "Resume") : say("إيقاف طارئ", "Emergency pause"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(say("إلغاء", "Cancel")) { dismiss() }.disabled(model.busy) } }
            .interactiveDismissDisabled(model.busy)
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - السجل (GET /api/audit)

struct NahjAuditScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @State private var filter = "all"
    @State private var shown = 40
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("السجل", "Audit"), read: .audit) { json in
            let all = Array(json["audit"]["auditEvents"].array.reversed())      // newest first
            let list = filter == "all" ? all : all.filter { $0["status"].string == filter }
            if all.isEmpty {
                KitEmptyView(symbol: "clock.arrow.circlepath", title: say("السجل فارغ", "The log is empty"),
                             message: say("كل ما يفعله نهج والفريق يُسجَّل هنا.", "Everything Nahj and your team do is recorded here."))
            } else {
                NahjPage {
                    Picker(say("التصفية", "Filter"), selection: $filter) {
                        Text(say("الكل", "All")).tag("all")
                        Text(NMore.audit("warning", arabic: ar)).tag("warning")
                        Text(NMore.audit("intercepted", arabic: ar)).tag("intercepted")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: filter) { _ in shown = 40 }
                    if list.isEmpty {
                        Text(say("لا أحداث بهذا التصنيف.", "No events of this kind.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
                    }
                    LazyVStack(spacing: 8) {
                        ForEach(Array(list.prefix(shown).enumerated()), id: \.offset) { _, e in
                            let status = e["status"].string
                            NahjRow(symbol: status == "intercepted" ? "hand.raised.fill" : status == "warning" ? "exclamationmark.triangle.fill" : e["actorType"].string == "ai" ? "sparkles" : "person.fill",
                                    tint: status == "intercepted" ? KitTheme.danger : status == "warning" ? KitTheme.warning : KitTheme.accent,
                                    title: NLabels.dataText(e["action"].string, arabic: ar),
                                    subtitle: [NLabels.dataText(e["details"].string, arabic: ar),
                                               [NLabels.dataText(e["actorName"].string, arabic: ar), NDates.relative(e["at"].string, arabic: ar) ?? e["timestamp"].string ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")]
                                        .filter { !$0.isEmpty }.joined(separator: "\n")) {
                                NahjPill(text: NMore.risk(e["risk"].string, arabic: ar), tint: riskTint(e["risk"].string))
                            }
                            .kitCard(padding: KitTheme.Space.m)
                        }
                        if list.count > shown {
                            NahjSecondaryButton(title: say("أظهر المزيد", "Show more")) { shown += 40 }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - الأثر (GET /api/analytics)

struct NahjAnalyticsScreen: View {
    @ObservedObject private var native = NahjNative.shared
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("الأثر", "Impact"), read: .analytics) { json in
            let k = json["analytics"]["kpis"]
            let top = json["analytics"]["topSkillsByUsage"].array
            let maxUse = top.compactMap { $0["usageCount"].int }.max() ?? 0
            NahjPage {
                NahjStatGrid {
                    NahjStat(value: "\(k["totalTasksCompleted"].int ?? 0)", label: say("مهام منجزة", "TASKS DONE"), symbol: "checkmark.circle", tint: KitTheme.success)
                    NahjStat(value: NNumbers.hours(k["totalHoursSaved"].double ?? 0, arabic: ar), label: say("وقت موفَّر", "TIME SAVED"), symbol: "clock", tint: KitTheme.success)
                    NahjStat(value: NMore.percent(k["automationRatePercent"].double), label: say("نسبة الأتمتة", "AUTOMATION"), symbol: "gearshape.2", tint: KitTheme.info)
                    NahjStat(value: NMore.percent(k["shadowMatchRatePercent"].double), label: say("تطابق الظل", "SHADOW MATCH"), symbol: "person.2.wave.2", tint: KitTheme.info)
                    NahjStat(value: NMore.percent(k["errorRatePercent"].double), label: say("نسبة الخطأ", "ERROR RATE"), symbol: "exclamationmark.triangle", tint: KitTheme.warning)
                    NahjStat(value: NMore.percent(k["humanTakeoverPercent"].double), label: say("تدخّل بشري", "HUMAN TAKEOVER"), symbol: "hand.raised", tint: KitTheme.warning)
                    NahjStat(value: NMore.percent(k["institutionalCoverageScore"].double), label: say("تغطية المعرفة", "COVERAGE"), symbol: "books.vertical", tint: KitTheme.accent)
                }
                if !top.isEmpty {
                    VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                        NahjSectionTitle(title: say("أكثر المهارات استعمالاً", "Most-used skills"), symbol: "chart.bar.fill")
                        ForEach(Array(top.enumerated()), id: \.offset) { _, s in
                            NahjBar(label: NLabels.dataText(s["name"].string, arabic: ar), value: s["usageCount"].int ?? 0, total: max(maxUse, 1))
                        }
                    }
                    .kitCard()
                }
                Text(say("كل رقم يُحسب من سجلات حقيقية؛ ما لم تكفِ بياناته يظهر «—».", "Every number is computed from real records; one without enough data shows “—”."))
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary)
                NahjOpenWeb(ar: ar, title: say("افتح في الويب للأساس والاتجاه", "Open on the web for the basis and trend"))
            }
        }
    }
}

// MARK: - الربط (GET /api/connections)

struct NahjConnectionsScreen: View {
    @ObservedObject private var native = NahjNative.shared
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("الربط", "Connections"), read: .connections) { json in
            let list = json["connections"]["connectors"].array
            if list.isEmpty {
                KitEmptyView(symbol: "powerplug", title: say("لا وصلات بعد", "No connections yet"))
            } else {
                NahjPage {
                    VStack(spacing: 10) {
                        ForEach(list, id: \.self) { c in
                            let status = c["status"].string
                            let live = c["mode"].string == "live"
                            NahjRow(symbol: "powerplug", tint: status == "healthy" ? KitTheme.success : status == "degraded" ? KitTheme.warning : KitTheme.textSecondary,
                                    title: NLabels.dataText(c["name"].string, arabic: ar),
                                    subtitle: NLabels.dataText(c["lastSync"].string, arabic: ar)) {
                                VStack(alignment: .trailing, spacing: 4) {
                                    NahjPill(text: NMore.connectorStatus(status, arabic: ar), tint: status == "healthy" ? KitTheme.success : status == "degraded" ? KitTheme.warning : KitTheme.textSecondary)
                                    // Honest: a simulated connector says so.
                                    NahjPill(text: live ? say("حيّة", "Live") : say("محاكاة", "Simulated"), tint: live ? KitTheme.success : KitTheme.info)
                                }
                            }
                            .kitCard(padding: KitTheme.Space.m)
                        }
                    }
                    NahjOpenWeb(ar: ar, title: say("افتح في الويب لاختبار وصلة", "Open on the web to test a connection"))
                }
            }
        }
    }
}

// MARK: - الأشخاص (GET /api/people/coverage)

struct NahjPeopleScreen: View {
    @ObservedObject private var native = NahjNative.shared
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("الأشخاص", "People"), read: .people) { json in
            let cov = json["people"]["coverage"]
            let single = cov["singlePoints"].array
            let people = cov["people"].array
            if (cov["total"].int ?? 0) == 0 {
                KitEmptyView(symbol: "person.crop.circle.badge.checkmark", title: say("لا مهارات لقياس التغطية", "No skills to measure coverage"))
            } else {
                NahjPage {
                    NahjStatGrid {
                        NahjStat(value: NMore.percent(cov["score"].double), label: say("تغطية المعرفة", "KNOWLEDGE COVERAGE"), symbol: "books.vertical", tint: KitTheme.success)
                        NahjStat(value: "\(single.count)", label: say("نقاط اعتماد على شخص", "SINGLE POINTS"), symbol: "person.fill.xmark", tint: single.isEmpty ? KitTheme.success : KitTheme.warning)
                    }
                    if !single.isEmpty {
                        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                            NahjSectionTitle(title: say("مهارات بلا بديل", "Skills with no backup"), meta: "\(single.count)", symbol: "exclamationmark.triangle")
                            ForEach(single, id: \.self) { s in
                                NahjRow(symbol: "person.fill.xmark", tint: riskTint(s["riskLevel"].string),
                                        title: NLabels.dataText(s["name"].string, arabic: ar),
                                        subtitle: NLabels.dataText(s["ownerName"].string, arabic: ar)) {
                                    NahjPill(text: NMore.level(s["autonomyLevel"].int))
                                }
                            }
                        }
                        .kitCard()
                    }
                    VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                        NahjSectionTitle(title: say("أصحاب المهارات", "Skill owners"), meta: "\(people.count)", symbol: "person.2")
                        ForEach(people, id: \.self) { p in
                            NahjRow(symbol: "person.crop.circle", title: NLabels.dataText(p["name"].string, arabic: ar),
                                    subtitle: say("\(p["skills"].array.count) مهارة", "\(p["skills"].array.count) skills")) {
                                if (p["soleSkills"].int ?? 0) > 0 {
                                    NahjPill(text: say("\(p["soleSkills"].int ?? 0) بلا بديل", "\(p["soleSkills"].int ?? 0) with no backup"), tint: KitTheme.warning)
                                }
                            }
                        }
                    }
                    .kitCard()
                    NahjOpenWeb(ar: ar, title: say("افتح في الويب لإسناد بديل", "Open on the web to assign a backup"))
                }
            }
        }
    }
}

// MARK: - النشاط (GET /api/sectors)

struct NahjSectorsScreen: View {
    @ObservedObject private var native = NahjNative.shared
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("النشاط", "Sector"), read: .sectors) { json in
            let list = json["sectors"]["sectors"].array
            let current = json["sectors"]["current"].string
            NahjPage {
                // Switching a sector erases the organisation's skills and policies: it stays on the web, behind its own confirmation.
                NahjBanner(message: say("تبديل النشاط يمحو المهارات والسياسات وحالات العمل، لذا يبقى في الويب بتأكيد صريح.",
                                        "Switching sector erases skills, policies and cases, so it stays on the web behind an explicit confirmation."),
                           tone: KitTheme.info, symbol: "info.circle.fill")
                VStack(spacing: 10) {
                    ForEach(list, id: \.self) { s in
                        let isCurrent = s["code"].string == current
                        NahjRow(symbol: isCurrent ? "building.2.fill" : "building.2", tint: isCurrent ? KitTheme.success : KitTheme.accent,
                                title: NLabels.dataText(ar ? (s["nameAr"].string ?? "") : (s["nameEn"].string ?? s["nameAr"].string ?? ""), arabic: ar),
                                subtitle: NLabels.dataText(s["descriptionAr"].string, arabic: ar)) {
                            if isCurrent { NahjPill(text: say("الحالي", "Current"), tint: KitTheme.success) }
                        }
                        .kitCard(padding: KitTheme.Space.m)
                    }
                }
                NahjOpenWeb(ar: ar, title: say("افتح في الويب لتبديل النشاط", "Open on the web to switch sector"))
            }
        }
    }
}
