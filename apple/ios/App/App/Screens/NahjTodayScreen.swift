import SwiftUI

// MARK: - اليوم (GET /api/today, /api/approvals, /api/learn, /api/work)

@MainActor
final class NahjTodayModel: ObservableObject {
    let resource = KitResource<NTodayBundle>()
    /// For a new organisation only: what the first-steps card ticks off.
    @Published var skillsReviewed = false
    @Published var practiceCount = 0
    private var native: NahjNative { NahjNative.shared }
    private static let key = "today"

    func load(force: Bool = false) async {
        guard native.isSignedIn else { return }
        await resource.load(key: Self.key, store: native.store, force: force) { [native] in
            // A role that may not read one list (403/404) still sees the rest: that list is simply empty.
            async let today: NToday = native.api.get("/api/today")
            async let approvals: NApprovalList = Self.soft(NApprovalList(approvalRequests: [])) { try await native.api.get("/api/approvals") }
            async let learn: NLearnList = Self.soft(NLearnList(proposals: [])) { try await native.api.get("/api/learn") }
            async let work: NWorkList = Self.soft(NWorkList(workItems: [])) { try await native.api.get("/api/work") }
            // The map's extra figures (the page reads the same lists): any one that fails stays unread («—»).
            async let governance: NJSON? = try? native.api.get("/api/governance")
            async let analytics: NJSON? = try? native.api.get("/api/analytics")
            async let practice: NJSON? = try? native.api.get("/api/practice")
            var bundle = try await NTodayBundle(today: today, approvals: approvals.approvalRequests, proposals: learn.proposals, work: work.workItems)
            let (gov, stats, cases) = await (governance, analytics, practice)
            bundle.policiesActive = gov?["governance"]["policiesActive"].int
            if let trend = stats?["trend"], trend["available"].bool == true {
                bundle.activityTrend = trend["points"].array.map { $0["events"].int ?? 0 }
            }
            bundle.practiceCount = cases.map { $0["testCases"].array.count }
            return bundle
        }
        if let b = resource.value {
            // What leaves the app: the widget's reading and the Spotlight entries (the same lists the screen shows).
            // The demo's lists are never written outside the app: they would read as real there.
            NahjCompanion.shared.update(native.demo ? nil : NahjBriefingBuild.make(bundle: b, account: native.account, role: native.role, arabic: native.arabic))
            NahjCompanion.shared.index(NahjSpot.items(from: b, arabic: native.arabic))
            // The card follows only a reading the server has just answered. An offline copy (the refresh failed) must not
            // update or end a card the server's pushes made newer.
            if case .loaded(_, false, _) = resource.state {
                #if os(iOS)
                NahjWidgetLink.shared.update(account: native.account, role: native.role, arabic: native.arabic, demo: native.demo, force: true)
                #endif
                NahjCompanion.shared.updateLive(NahjLiveBuild.state(bundle: b, arabic: native.arabic, role: native.role, account: native.account),
                                                newest: NahjLiveBuild.newest(bundle: b, role: native.role, account: native.account))
                // The Apple Watch follows the same fresh answer (kinds, levels, times and counts only). Not in the Mac app.
                #if os(iOS)
                NahjWatchLink.shared.today(b)
                #endif
            }
            if b.isFresh { await loadFirstSteps() }
        }
    }

    private func loadFirstSteps() async {
        struct Skills: Decodable { var skills: [S]; struct S: Decodable { var status: String? } }
        struct Practice: Decodable { var testCases: [Empty]; struct Empty: Decodable {} }
        if let s: Skills = try? await native.api.get("/api/skills") { skillsReviewed = s.skills.contains { $0.status != "draft" } }
        if let p: Practice = try? await native.api.get("/api/practice") { practiceCount = p.testCases.count }
    }

    nonisolated static func soft<T>(_ fallback: T, _ body: () async throws -> T) async throws -> T {
        do { return try await body() }
        catch KitError.forbidden { return fallback }
        catch KitError.notFound { return fallback }
    }
}

struct NahjTodayScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @EnvironmentObject private var actions: NahjHostActions
    @StateObject private var model = NahjTodayModel()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjStack {
            Group {
                if !native.settled { KitSkeletonList(rows: 4) }
                else if !native.isSignedIn { NahjSignedOut(arabic: ar) }
                else {
                    KitResourceView(resource: model.resource, retry: { Task { await model.load(force: true) } }) { bundle in
                        content(bundle)
                    }
                }
            }
            .kitBackdrop()
            .navigationTitle(say("اليوم", "Today"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                NahjMenu(arabic: ar, refresh: native.isSignedIn ? { Task { await model.load(force: true) } } : nil)
            }
        }
        .task(id: native.account) { await model.load() }
        .onAppear { Task { await model.load(force: true) } }
        .onChange(of: scenePhase) { phase in if phase == .active { Task { await model.load(force: true) } } }
        .onReceive(NotificationCenter.default.publisher(for: .nahjReturnedFromPage)) { _ in Task { await model.load(force: true) } }
        .onReceive(NotificationCenter.default.publisher(for: .nahjDataChanged)) { _ in Task { await model.load(force: true) } }
    }

    // MARK: Content

    private func content(_ b: NTodayBundle) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                header
                if b.isFresh { firstSteps }
                pulse(b)
                needsYou(b).kitReveal(delay: 0.04)
                workInMotion(b).kitReveal(delay: 0.08)
                memory(b.today.institutionalMemoryCoverage).kitReveal(delay: 0.12)
                sections(b)
                atlasRow
            }
            .padding(.horizontal, KitTheme.Space.l)
            .padding(.vertical, KitTheme.Space.m)
            .nahjReadable()
        }
        .refreshable { await model.load(force: true) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(say("نبض نهج", "NAHJ / PULSE")).font(.caption.weight(.heavy)).foregroundStyle(KitTheme.accent).tracking(ar ? 0 : 1)
            Text(say("العقل يعمل.", "The brain is working.")).font(.system(.largeTitle, design: .rounded).weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(say("ما يظهر هنا هو ما يحتاجك أنت. الباقي يمشي وحده أو ينتظر دوره.", "What appears here needs you. The rest runs or waits its turn."))
                .font(.subheadline).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            NahjPrimaryButton(title: say("علّم نهج", "Teach NAHJ"), symbol: "graduationcap") { actions.go("teach") }
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // The first steps of an organisation that has just begun: what to do first instead of empty zeros.
    private var firstSteps: some View {
        var steps: [(id: String, symbol: String, title: String, detail: String, done: Bool)] = [
            ("skills", "brain", say("راجع قوالب مهاراتك", "Review your skill templates"),
             say("عدّل خطواتها بما يطابق عملكم.", "Adjust steps to match how you work."), model.skillsReviewed),
            ("teach", "graduationcap", say("علّم نهج أول عملية", "Teach NAHJ a first process"),
             say("اكتب خطوات عمليةٍ يكررها موظفوك، ونهج يحوّلها إلى مهارة ويسألك عمّا لم يفهمه.", "Write the steps; NAHJ turns them into a skill."), false),
            ("practice", "book", say("درّبه قبل أن يعمل", "Practice before it works"),
             say("حالات اختبارٍ ومقارنةٌ بقرارات موظفيك — ولا ترتفع صلاحيته إلا بما يُثبته.", "Tests and shadow before any autonomy."), model.practiceCount > 0),
            ("simulator", "bubble.left.and.bubble.right", say("جرّب محادثة عميل", "Try a customer conversation"),
             say("اكتب كما يكتب عميلك، وشاهد متى يطلب نهج موافقتك.", "See when NAHJ asks for approval."), false),
        ]
        // The page adds «Add your team» for an admin or the platform owner only (canManageAccounts).
        if native.role == "admin" || native.role == "owner" {
            steps.insert(("accounts", "person.2", say("أضف فريقك", "Add your team"),
                          say("حسابٌ لكل موظف بدوره: مدير يعتمد، وموظف يشغّل، ومشاهد يطّلع.", "One account per person, by role."), false), at: 2)
        }
        let done = steps.filter(\.done).count
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(say("البداية", "GETTING STARTED")).font(.caption.weight(.heavy)).foregroundStyle(KitTheme.accent)
                    Text(say("خطواتك الأولى مع نهج", "Your first steps")).font(KitTheme.headline())
                }
                Spacer()
                Text("\(done)/\(steps.count)").font(.subheadline.monospacedDigit()).foregroundStyle(KitTheme.textSecondary)
            }
            ProgressView(value: Double(done), total: Double(steps.count)).tint(KitTheme.accent)
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, s in
                Button { actions.go(s.id) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: s.done ? "checkmark.circle.fill" : "circle").foregroundStyle(s.done ? KitTheme.success : KitTheme.textSecondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(i + 1). \(s.title)").font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                            Text(s.detail).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: ar ? "chevron.left" : "chevron.right").font(.footnote).foregroundStyle(KitTheme.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(s.done ? .isSelected : [])
            }
        }
        .kitCard()
    }

    private func pulse(_ b: NTodayBundle) -> some View {
        let m = b.today.metrics
        // One column at accessibility sizes: the four tiles stack instead of squeezing side by side.
        return LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            NahjStat(value: "\(m?.auditEventsToday ?? 0)", label: say("نشاط اليوم", "ACTIVITY TODAY"), symbol: "waveform.path.ecg", tint: KitTheme.success,
                     spark: (b.activityTrend?.count ?? 0) > 1 ? b.activityTrend?.map(Double.init) : nil)
            NahjStat(value: NNumbers.hours(m?.hoursSavedThisMonth ?? 0, arabic: ar), label: say("وقت مستعاد", "TIME BACK"), symbol: "clock", tint: KitTheme.success)
            NahjStat(value: "\(b.openProposals.count)", label: say("تعلّم", "LEARNING"), symbol: "sparkles", tint: KitTheme.success)
            NahjStat(value: "\(b.needsYou)", label: say("قرارك", "NEEDS YOU"), symbol: "checkmark.shield", tint: b.needsYou > 0 ? KitTheme.warning : KitTheme.success)
        }
    }

    private func needsYou(_ b: NTodayBundle) -> some View {
        let approvals = b.pendingApprovals
        let signals = Array(b.openProposals.prefix(2))
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("إشارة تحتاجك", "Needs you"), meta: "\(approvals.count + b.openProposals.count)", symbol: "checkmark.shield")
            if approvals.isEmpty && signals.isEmpty {
                Text(say("لا شيء ينتظرك الآن. ما يحتاج قرارك يظهر هنا.", "Nothing needs you right now.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            }
            ForEach(approvals) { a in
                Button { actions.openApproval(a.id) } label: {
                    cardRow(symbol: "checkmark.shield.fill", tint: KitTheme.danger, title: say("قرارٌ ينتظر موافقتك", "Awaiting your approval"),
                            subtitle: NLabels.dataText(a.workTitle, arabic: ar),
                            trailing: NDates.relative(a.requestedAt, arabic: ar))
                }
                .buttonStyle(KitPress())
            }
            ForEach(signals) { p in
                Button { actions.go("learn") } label: {
                    cardRow(symbol: p.isConflict ? "exclamationmark.triangle.fill" : "lightbulb.fill", tint: p.isConflict ? KitTheme.warning : KitTheme.info,
                            title: NLabels.dataText(ar ? p.title : (p.titleEn ?? p.title), arabic: ar),
                            subtitle: "\(p.observedCasesCount) " + say("حالة", "cases"), trailing: nil)
                }
                .buttonStyle(KitPress())
            }
        }
        .kitCard()
    }

    private func cardRow(symbol: String, tint: Color, title: String, subtitle: String, trailing: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
                Text(subtitle).font(.footnote).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading).lineLimit(3)
            }
            Spacer(minLength: 6)
            if let trailing { Text(trailing).font(.caption).foregroundStyle(KitTheme.textSecondary) }
            Image(systemName: ar ? "chevron.left" : "chevron.right").font(.footnote).foregroundStyle(KitTheme.textSecondary).accessibilityHidden(true)
        }
        .padding(12)
        .frame(minHeight: 56)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func workInMotion(_ b: NTodayBundle) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("العمل يتحرك", "Work in motion"), meta: say("الآن", "NOW"), symbol: "point.3.connected.trianglepath.dotted")
            if b.activeWork.isEmpty {
                Text(say("لا حالات عمل جارية بعد. تبدأ حين تُفعَّل أول مهارة أو تصل أول محادثة.", "No work in motion yet."))
                    .font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            }
            ForEach(b.activeWork) { w in
                Button { actions.go("work") } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Circle().fill(NLabels.riskTint(w.riskLevel)).frame(width: 8, height: 8).accessibilityHidden(true)
                            Text(w.code).font(.caption.weight(.bold).monospaced()).foregroundStyle(KitTheme.textSecondary)
                        }
                        Text(NLabels.dataText(w.displayName, arabic: ar)).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
                        Text(NLabels.workState(w.state, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                        NahjStepper(steps: NWork.steps(w.state, arabic: ar), compact: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KitTheme.surfaceRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(KitPress())
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(w.code), \(NLabels.dataText(w.displayName, arabic: ar)), \(NLabels.workState(w.state, arabic: ar))")
            }
        }
        .kitCard()
    }

    private func memory(_ m: NToday.Memory?) -> some View {
        let documented = m?.documentedSkills ?? 0, single = m?.singlePersonDependencies ?? 0, ready = m?.candidatesForAutomation ?? 0
        let undocumented = m?.undocumentedProcesses.map(String.init) ?? "—"
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("ذاكرة العمل الحيّة", "Living operational memory"), symbol: "brain")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                glyph("\(documented)", say("موثقة", "Verified"), "checkmark.seal")
                glyph(undocumented, say("غير موثقة", "Undocumented"), "questionmark.folder")
                glyph("\(single)", say("تعتمد على شخص", "Single-person"), "exclamationmark.triangle")
                glyph("\(ready)", say("جاهزة للترقية", "Ready to promote"), "arrow.up.circle")
            }
            if documented > 0, single + ready <= documented {
                memoryBar(documented: documented, single: single, ready: ready)
            }
        }
        .kitCard()
    }

    private func glyph(_ value: String, _ label: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(KitTheme.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(KitTheme.number(.title3)).foregroundStyle(KitTheme.textPrimary)
                Text(label).font(.caption).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func memoryBar(documented: Int, single: Int, ready: Int) -> some View {
        let rest = documented - single - ready
        let segs: [(Int, Color, String)] = [(single, KitTheme.warning, say("تعتمد على شخص", "Single-person")),
                                            (ready, KitTheme.success, say("جاهزة للترقية", "Ready to promote")),
                                            (rest, KitTheme.separator, say("باقي الموثّقة", "Other documented"))]
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(Array(segs.enumerated()), id: \.offset) { _, s in
                        if s.0 > 0 { Capsule().fill(s.1).frame(width: max(4, g.size.width * CGFloat(s.0) / CGFloat(documented))) }
                    }
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            Text(segs.filter { $0.0 > 0 }.map { "\($0.2) \($0.0)" }.joined(separator: " · ")).font(.caption).foregroundStyle(KitTheme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(segs.map { "\($0.2): \($0.0)" }.joined(separator: "، ") + (ar ? " من \(documented)" : " of \(documented)"))
    }

    /// The map of the page's sections (its AppHub): every node with its own figure, each opens its destination.
    private func sections(_ b: NTodayBundle) -> some View {
        let m = b.today.institutionalMemoryCoverage
        let metrics = b.today.metrics
        struct Node { let id: String, symbol: String, label: String, value: String, hint: String?, attention: Bool }
        let nodes: [Node] = [
            Node(id: "learn", symbol: "sparkles", label: say("يتعلّم", "Learn"), value: "\(b.openProposals.count)",
                 hint: say("اقتراح تعلّم بانتظارك", "proposals waiting"), attention: false),
            Node(id: "skills", symbol: "brain", label: say("المهارات", "Skills"), value: "\(m?.activeSkills ?? 0)",
                 hint: say("مهارة فعّالة من \(m?.documentedSkills ?? 0) موثّقة", "active of \(m?.documentedSkills ?? 0) documented"), attention: false),
            Node(id: "practice", symbol: "book", label: say("التدرّب", "Practice"), value: b.practiceCount.map(String.init) ?? "—",
                 hint: b.practiceCount == nil ? nil : say("حالة اختبار", "test cases"), attention: false),
            Node(id: "work", symbol: "point.3.connected.trianglepath.dotted", label: say("العمل", "Work"), value: "\(b.workActive)",
                 hint: say("حالة عمل جارية", "work items in progress"), attention: false),
            Node(id: "simulator", symbol: "bubble.left.and.bubble.right", label: say("المحادثة", "Simulator"), value: "—", hint: nil, attention: false),
            Node(id: "connections", symbol: "powerplug", label: say("الربط", "Connections"), value: "—", hint: nil, attention: false),
            Node(id: "analytics", symbol: "chart.bar", label: say("الأثر", "Impact"), value: NNumbers.hours(metrics?.hoursSavedThisMonth ?? 0, arabic: ar),
                 hint: say("وقت مستعاد هذا الشهر", "time back this month"), attention: false),
            Node(id: "control", symbol: "checkmark.shield", label: say("الحوكمة", "Control"), value: b.policiesActive.map(String.init) ?? "—",
                 hint: b.policiesActive == nil ? nil : say("سياسة فعّالة", "active policies"), attention: false),
            Node(id: "people", symbol: "person.crop.circle.badge.checkmark", label: say("الأشخاص", "People"), value: "\(m?.singlePersonDependencies ?? 0)",
                 hint: say("مهارة تعتمد على شخص واحد", "single-person skills"), attention: (m?.singlePersonDependencies ?? 0) > 0),
            Node(id: "audit", symbol: "clock.arrow.circlepath", label: say("السجل", "Audit"), value: "\(metrics?.auditEventsToday ?? 0)",
                 hint: say("حدث مسجّل اليوم", "events today"), attention: false),
        ]
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("خريطة نهج", "NAHJ map"), meta: say("\(m?.documentedSkills ?? 0) مهارة موثقة", "\(m?.documentedSkills ?? 0) documented"), symbol: "circle.hexagongrid")
            LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(nodes, id: \.id) { n in
                    Button { actions.go(n.id) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: n.symbol).font(.footnote.weight(.bold)).foregroundStyle(n.attention ? KitTheme.warning : KitTheme.accent)
                                    .frame(width: 28, height: 28).background(Circle().fill((n.attention ? KitTheme.warning : KitTheme.accent).opacity(0.14)))
                                    .accessibilityHidden(true)
                                Text(n.label).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                                Spacer(minLength: 0)
                                Image(systemName: ar ? "chevron.left" : "chevron.right").font(.caption).foregroundStyle(KitTheme.textSecondary).accessibilityHidden(true)
                            }
                            Text(n.value).font(KitTheme.number(.title3)).foregroundStyle(n.value == "—" ? KitTheme.textSecondary : KitTheme.textPrimary)
                            if let hint = n.hint { Text(hint).font(.caption).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true) }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                        .background((n.attention ? KitTheme.warning : KitTheme.accent).opacity(0.06), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 4, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(KitPress())
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel([n.label, n.value, n.hint ?? ""].filter { !$0.isEmpty }.joined(separator: "، "))
                }
            }
        }
        .kitCard()
    }

    /// The living atlas is a drawing of the whole brain in motion: it stays on the web.
    private var atlasRow: some View {
        NahjSecondaryButton(title: say("افتح الأطلس الحي في الويب", "Open the living atlas on the web"), symbol: "safari") { actions.showPage() }
    }
}
