import SwiftUI
import Charts

// MARK: - Native sections under «المزيد»: التدرّب، الحوكمة، السجل، الأثر، الربط، الأشخاص، النشاط
//
// Each one reads what the page reads and draws it in the app's own language. The writes here are exactly the page's own
// requests (same path, same body): run practice / shadow, emergency pause / resume, test a connector, try a cloud copy,
// assign a backup colleague. Anything destructive or long (switching sector, skill promotion) stays on the page.
// The server judges every role; a button the account may not use simply answers 403 in words.
// «المهارات» is the page itself (see NahjScreen).

@MainActor
final class NahjMoreModel: ObservableObject {
    let resource = KitResource<NJSON>()
    let read: NMoreRead
    private var native: NahjNative { NahjNative.shared }

    init(_ read: NMoreRead) { self.read = read }

    func load(force: Bool = false) async {
        guard native.isSignedIn else { return }
        let parts = read.parts
        let optional = read.optional
        await resource.load(key: "more." + read.key, store: native.store, force: force) { [native] in
            var merged: [String: NJSON] = [:]
            for part in parts { merged[part.name] = try await native.api.get(part.path) as NJSON }
            for part in optional { merged[part.name] = (try? await native.api.get(part.path) as NJSON) ?? .null }
            return .object(merged)
        }
    }
}

/// What an action said: the page's toast, kept inline on the screen.
struct NahjNotice: Equatable {
    let text: String
    let failed: Bool
}

/// The page's own POSTs, one at a time: a second tap while one is on its way does nothing.
@MainActor
final class NahjActionModel: ObservableObject {
    @Published var busy: String?
    @Published var notice: NahjNotice?
    private var native: NahjNative { NahjNative.shared }

    @discardableResult
    func post(_ key: String, _ path: String, json: [String: Any] = [:]) async -> NJSON? {
        guard busy == nil else { return nil }
        busy = key
        notice = nil
        defer { busy = nil }
        do {
            let answer: NJSON = try await native.api.send("POST", path, json: json)
            native.dataChanged()
            return answer
        } catch let error as KitError {
            notice = NahjNotice(text: NahjCopy.message(error, arabic: native.arabic), failed: true)
            KitHaptics.error()
        } catch {
            notice = NahjNotice(text: KitError.server(0, nil).message, failed: true)
            KitHaptics.error()
        }
        return nil
    }

    func tell(_ text: String, failed: Bool = false) {
        notice = NahjNotice(text: text, failed: failed)
        if failed { KitHaptics.error() } else { KitHaptics.success() }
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
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) { content() }
                .padding(KitTheme.Space.l)
                .nahjReadable(760)
        }
    }
}

/// The page's header: eyebrow, a short title, a hint.
private struct NahjHeading: View {
    let eyebrow: String
    let title: String
    var hint: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow).font(.caption.weight(.heavy)).foregroundStyle(KitTheme.accent)
            Text(title).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(KitTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
            if let hint { Text(hint).font(.subheadline).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The tiles stack in one column at accessibility sizes.
private struct NahjStatGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var minimum: CGFloat = 150
    @ViewBuilder var content: () -> Content
    var body: some View {
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: minimum), spacing: 10)], spacing: 10) {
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
    var valueText: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(label).font(.footnote).fixedSize(horizontal: false, vertical: true); Spacer(); Text(valueText ?? "\(value)").font(.footnote.monospacedDigit().weight(.semibold)) }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(KitTheme.separator.opacity(0.5))
                    Capsule().fill(tint)
                        .frame(width: drawn || reduceMotion ? max(value > 0 ? 6 : 0, g.size.width * CGFloat(total > 0 ? Double(value) / Double(total) : 0)) : 0)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
        .onAppear { withAnimation(KitMotion.animation(.easeOut(duration: 0.7), reduce: reduceMotion)) { drawn = true } }
        .accessibilityElement(children: .combine)
    }
}

private struct NahjNoticeView: View {
    let notice: NahjNotice?
    var body: some View {
        if let notice {
            NahjBanner(message: notice.text, tone: notice.failed ? KitTheme.warning : KitTheme.success,
                       symbol: notice.failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .transition(.opacity)
        }
    }
}

/// A grid of dots, one per case: filled = passed / matched, warning = failed / drifted, hollow = not run yet.
private struct NahjDots: View {
    enum Dot { case ok, bad, warn, none }
    let dots: [Dot]
    let label: String
    private func tint(_ d: Dot) -> Color {
        switch d { case .ok: return KitTheme.success; case .bad: return KitTheme.danger; case .warn: return KitTheme.warning; case .none: return KitTheme.separator }
    }
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 16, maximum: 16), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(Array(dots.enumerated()), id: \.offset) { _, d in
                Circle()
                    .fill(d == .none ? Color.clear : tint(d))
                    .overlay(Circle().strokeBorder(tint(d), lineWidth: d == .none ? 1.5 : 0))
                    .frame(width: 14, height: 14)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// Stages drawn large (the page's DnaStepper size lg): a disc per stage, a line between them.
private struct NahjStages: View {
    let steps: [NStep]
    let symbols: [String]
    @ObservedObject private var native = NahjNative.shared
    private func tint(_ s: NStep.State) -> Color {
        switch s { case .done: return KitTheme.success; case .current: return KitTheme.accent; case .pending: return KitTheme.separator; default: return KitTheme.warning }
    }
    private func word(_ s: NStep.State) -> String {
        let ar = native.arabic
        switch s {
        case .done: return ar ? "تمّت" : "done"
        case .current: return ar ? "الآن" : "current"
        case .pending: return ar ? "لاحقاً" : "upcoming"
        case .returned: return ar ? "رُفعت" : "returned"
        case .blocked: return ar ? "موقوفة" : "blocked"
        }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                VStack(spacing: 6) {
                    Image(systemName: s.state == .done ? "checkmark" : (i < symbols.count ? symbols[i] : "circle"))
                        .font(.headline)
                        .foregroundStyle(s.state == .pending ? KitTheme.textSecondary : Color.white)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(s.state == .pending ? KitTheme.separator.opacity(0.5) : tint(s.state)))
                        .overlay(Circle().strokeBorder(tint(s.state).opacity(s.state == .current ? 0.35 : 0), lineWidth: 6).padding(-5))
                    Text(s.label).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                    Text(word(s.state)).font(.caption2).foregroundStyle(KitTheme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                if i < steps.count - 1 {
                    Capsule().fill(s.state == .done ? KitTheme.success : KitTheme.separator)
                        .frame(height: 3).frame(maxWidth: 60).padding(.top, 22)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(steps.map { "\($0.label): \(word($0.state))" }.joined(separator: "، "))
    }
}

/// A row of day cells whose depth of colour is that day's count (the page's DnaHeat).
private struct NahjHeatStrip: View {
    let title: String
    let values: [Int]
    let labels: [String]
    var tint: Color = KitTheme.accent
    var body: some View {
        let top = max(values.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
            HStack(spacing: 2) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(v == 0 ? KitTheme.separator.opacity(0.4) : tint.opacity(0.22 + 0.78 * Double(v) / Double(top)))
                        .frame(maxWidth: .infinity).frame(height: 18)
                }
            }
            HStack {
                Text(labels.first ?? "").font(.caption2.monospacedDigit())
                Spacer()
                Text(labels.last ?? "").font(.caption2.monospacedDigit())
            }
            .foregroundStyle(KitTheme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + ": " + zip(labels, values).map { "\($0.0) \($0.1)" }.joined(separator: "، "))
    }
}

// MARK: - التدرّب (GET /api/practice; POST /api/practice/run, /api/shadow/run)

struct NahjPracticeScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @StateObject private var act = NahjActionModel()
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("التدرّب", "Practice"), read: .practice) { json in
            let cases = json["practice"]["testCases"].array
            let shadow = json["practice"]["shadowComparisons"].array
            let stats = NPractice(cases: cases, shadow: shadow)
            NahjPage {
                NahjHeading(eyebrow: say("التخرّج والتقييم", "GRADUATION / EVALS"),
                            title: say("قبل أن يعمل… يثبت نفسه.", "Before it works, it proves itself."),
                            hint: say("اختبارات ثم ظل حقيقي. الاستقلالية تُكتسب ولا تُمنح.", "Practice first. Shadow next. Autonomy is earned."))
                NahjNoticeView(notice: act.notice)
                graduation(stats)
                casesCard(cases, stats)
                shadowCard(shadow, stats)
            }
        }
    }

    private func graduation(_ s: NPractice) -> some View {
        VStack(spacing: KitTheme.Space.l) {
            NahjStages(steps: s.steps(arabic: ar), symbols: ["flask", "arrow.triangle.branch", "checkmark.shield"])
            NahjRing(value: s.total > 0 ? Double(s.passed) : nil, max: Double(max(1, s.total)), size: 148, stroke: 10,
                     label: s.total > 0 ? "\(s.passed)/\(s.total)" : "—", sublabel: say("اجتياز", "practice pass"), tint: KitTheme.success,
                     accessibilityText: ar ? "اجتياز \(s.passed) من \(s.total)" : "Practice pass \(s.passed) of \(s.total)")
            Text(ar ? "العتبة \(NPractice.minPassRate)% نجاحاً و\(NPractice.minShadowAgreement)% توافقاً قبل الاعتماد."
                    : "The gate needs \(NPractice.minPassRate)% pass and \(NPractice.minShadowAgreement)% agreement before approval.")
                .font(.footnote).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            NahjPrimaryButton(title: act.busy == "practice" ? say("يختبر...", "Running...") : say("شغّل الاختبارات", "Run practice"),
                              symbol: "play.fill", busy: act.busy == "practice", disabled: act.busy != nil) {
                KitHaptics.select()
                Task { await runPractice() }
            }
        }
        .frame(maxWidth: .infinity)
        .kitCard()
    }

    private func casesCard(_ cases: [NJSON], _ s: NPractice) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("حالات الاختبار", "Practice cases"), meta: "\(s.passed)/\(s.total)", symbol: "checklist")
            if cases.isEmpty {
                Text(say("لا حالات اختبار بعد.", "No practice cases yet.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            } else {
                NahjDots(dots: cases.map { (c: NJSON) -> NahjDots.Dot in NPractice.caseState(c) == "pass" ? .ok : NPractice.caseState(c) == "fail" ? .bad : .none },
                         label: ar ? "نتائج الاختبار: \(s.passed) من \(s.total) اجتازت" : "Practice results: \(s.passed) of \(s.total) passed")
                DisclosureGroup(say("عرض الكل (\(cases.count))", "Show all (\(cases.count))")) {
                    VStack(spacing: 8) {
                        ForEach(Array(cases.enumerated()), id: \.offset) { _, c in
                            let state = NPractice.caseState(c)
                            NahjRow(symbol: state == "pass" ? "checkmark.circle.fill" : state == "fail" ? "xmark.octagon.fill" : "flask",
                                    tint: state == "pass" ? KitTheme.success : state == "fail" ? KitTheme.danger : KitTheme.textSecondary,
                                    title: NLabels.dataText(c["name"].string, arabic: ar),
                                    subtitle: NLabels.dataText(c["discrepancy"].string ?? c["scenario"].string, arabic: ar)) {
                                VStack(alignment: .trailing, spacing: 4) {
                                    NahjPill(text: state == nil ? say("لم تُشغَّل", "Not run") : state == "pass" ? say("نجحت", "Passed") : say("فشلت", "Failed"),
                                             tint: state == nil ? KitTheme.textSecondary : state == "pass" ? KitTheme.success : KitTheme.danger)
                                    Text(NWords.latency(c["executionTimeMs"].double, arabic: ar)).font(.caption2.monospacedDigit()).foregroundStyle(KitTheme.textSecondary)
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.semibold))
                .tint(KitTheme.accent)
            }
        }
        .kitCard()
    }

    private func shadowCard(_ shadow: [NJSON], _ s: NPractice) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack(spacing: 12) {
                NahjRing(value: s.compared > 0 ? Double(s.matched) : nil, max: Double(max(1, s.compared)), size: 60, stroke: 6,
                         label: s.compared > 0 ? "\(s.matched)" : "—", tint: KitTheme.info,
                         accessibilityText: ar ? "توافق القرار مع الموظف \(s.matched) من \(s.compared)" : "Shadow agreement \(s.matched) of \(s.compared)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(say("موازاة الموظف", "SHADOW")).font(.caption.weight(.heavy)).foregroundStyle(KitTheme.accent)
                    Text("\(s.matched)/\(s.compared)").font(KitTheme.number(.title3))
                    if s.skipped > 0 {
                        Text(ar ? "\(s.skipped) بلا وقائع مسجَّلة — لم تُقارَن" : "\(s.skipped) not compared").font(.caption).foregroundStyle(KitTheme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            NahjPrimaryButton(title: act.busy == "shadow" ? say("يقارن...", "Comparing...") : say("شغّل مقارنة الظل", "Run shadow"),
                              symbol: "play.fill", busy: act.busy == "shadow", disabled: act.busy != nil, tone: KitTheme.info) {
                KitHaptics.select()
                Task { await runShadow() }
            }
            if !shadow.isEmpty {
                NahjDots(dots: shadow.map { (c: NJSON) -> NahjDots.Dot in
                    switch NPractice.shadowState(c) { case .match: return .ok; case .drift: return .warn; default: return .none }
                }, label: ar ? "توافق القرار مع الموظف: \(s.matched) من \(s.compared)" : "Shadow agreement: \(s.matched) of \(s.compared)")
                DisclosureGroup(say("عرض الكل (\(shadow.count))", "Show all (\(shadow.count))")) {
                    VStack(spacing: 8) {
                        ForEach(Array(shadow.enumerated()), id: \.offset) { _, c in shadowPair(c) }
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.semibold))
                .tint(KitTheme.accent)
            }
        }
        .kitCard()
    }

    private func shadowPair(_ c: NJSON) -> some View {
        let state = NPractice.shadowState(c)
        let mark: String = {
            switch state { case .pending: return "ellipsis"; case .unmeasured: return "questionmark.circle"; case .match: return "equal"; case .drift: return "notequal" }
        }()
        let tint: Color = state == .match ? KitTheme.success : state == .drift ? KitTheme.warning : KitTheme.textSecondary
        let human = NLabels.dataText(c["humanAction"].string ?? c["humanDecision"].string, arabic: ar)
        let ai = state == .pending ? say("بانتظار المقارنة", "pending") : NWords.decision(c["aiAction"].string ?? c["aiDecision"].string, arabic: ar)
        let markWord: String = {
            switch state { case .pending: return say("لم تُقارَن بعد", "not compared yet"); case .unmeasured: return say("لا وقائع مسجَّلة", "no recorded facts")
            case .match: return say("تطابق", "match"); case .drift: return say("انحراف", "drift") }
        }()
        return VStack(alignment: .leading, spacing: 6) {
            if let title = c["caseTitle"].string { Text(NLabels.dataText(title, arabic: ar)).font(.footnote.weight(.semibold)) }
            HStack(alignment: .center, spacing: 8) {
                Label { Text(human).font(.footnote).lineLimit(3) } icon: { Image(systemName: "person.fill").foregroundStyle(KitTheme.info) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: mark).font(.subheadline.weight(.bold)).foregroundStyle(tint)
                    .frame(width: 30, height: 30).background(Circle().fill(tint.opacity(0.14)))
                Label { Text(ai).font(.footnote).lineLimit(3) } icon: { Image(systemName: "sparkles").foregroundStyle(KitTheme.accent) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if state == .drift, let why = c["divergenceReason"].string {
                Text(NLabels.dataText(why, arabic: ar)).font(.caption).foregroundStyle(KitTheme.textSecondary)
            }
        }
        .padding(10)
        .background(tint.opacity(0.06), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(say("الموظف: ", "Staff: ") + human + "، " + markWord + "، " + say("نهج: ", "NAHJ: ") + ai)
    }

    private func runPractice() async {
        guard let a = await act.post("practice", "/api/practice/run") else { return }
        let rate = a["passRate"].double
        let passed = a["passedCount"].int ?? 0, total = a["totalCount"].int ?? 0
        if let rate {
            act.tell(ar ? "اكتمل التقييم — اجتازت \(passed) من \(total) (\(NNumbers.plain(rate))%)"
                        : "Practice complete — \(passed) of \(total) passed (\(NNumbers.plain(rate))%)", failed: rate < 100)
        } else {
            act.tell(say("لا حالات اختبار معرَّفة — لم يجرِ تقييم", "No practice cases defined — nothing was evaluated"))
        }
    }

    private func runShadow() async {
        guard let a = await act.post("shadow", "/api/shadow/run") else { return }
        if let rate = a["matchRate"].double {
            act.tell(ar ? "اكتملت المقارنة — توافق \(NNumbers.plain(rate))%" : "Shadow comparison complete — \(NNumbers.plain(rate))% agreement")
        } else {
            act.tell(say("لا حالات تحمل قراراً بشرياً — لم تجرِ مقارنة", "No case carries a staff decision — nothing was compared"))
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
            NahjPage {
                NahjHeading(eyebrow: say("الحوكمة والسلامة", "CONTROL / SAFETY"), title: say("الاستقلالية لها حدود.", "Autonomy has boundaries."),
                            hint: say("الأرقام هنا مشتقّة من سياسات مؤسستك وموافقاتها وسجلّ تدقيقها — لا من إعدادات عرض.",
                                      "These figures are derived from your own policies, approvals and audit trail."))
                shieldCard(paused: paused, pause: json["autopilot"]["pause"], count: autopilot.count)
                guardrails(gov)
                ladder(gov["autonomyDistribution"])
                policiesCard(policies)
            }
        }
        .sheet(item: Binding(get: { asking.map(NahjPauseAsk.init) }, set: { asking = $0?.resume })) { ask in
            NahjPauseSheet(resume: ask.resume, model: pause)
                .environment(\.layoutDirection, ar ? .rightToLeft : .leftToRight)
                .environment(\.locale, KitConfig.locale(english: !ar))
        }
    }

    private func shieldCard(paused: Bool, pause info: NJSON, count: Int) -> some View {
        let tint = paused ? KitTheme.danger : KitTheme.success
        let skills = info["skillIds"].array.count
        let by = NLabels.dataText(info["by"].string, arabic: ar)
        let reason = NLabels.dataText(info["reason"].string, arabic: ar)
        return VStack(spacing: KitTheme.Space.m) {
            ZStack {
                Circle().fill(RadialGradient(colors: [tint.opacity(0.28), tint.opacity(0.04)], center: .center, startRadius: 4, endRadius: 70))
                    .frame(width: 128, height: 128)
                Image(systemName: paused ? "pause.circle.fill" : "checkmark.shield.fill")
                    .font(.system(size: 56, weight: .semibold)).foregroundStyle(tint)
                    .symbolRenderingMode(.hierarchical)
            }
            .accessibilityHidden(true)
            Text(paused ? say("متوقف", "PAUSED") : say("محمي", "PROTECTED")).font(.caption.weight(.heavy)).foregroundStyle(tint)
            Text(paused ? say("التنفيذ متوقف", "Execution paused") : say("ضمن الحدود", "Within guardrails")).font(KitTheme.headline())
            if paused {
                Text(ar ? "أوقفه \(by) — \(reason) (\(skills) مهارة)" : "Paused by \(by) — \(reason) (\(skills) skills)")
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(say("\(count) مهارة تنفيذ تعمل بلا مراجعة لكل خطوة.", "\(count) execution skills are running."))
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
            }
            if canPause && (paused || count > 0) {
                NahjPrimaryButton(title: paused ? say("استأنف بعد المراجعة", "Resume safely") : say("إيقاف طارئ", "Emergency pause"),
                                  symbol: paused ? "checkmark.shield" : "light.beacon.max.fill", tone: paused ? KitTheme.brand : KitTheme.danger) {
                    KitHaptics.select()
                    pause.failure = nil
                    asking = paused
                }
            }
        }
        .frame(maxWidth: .infinity)
        .kitCard()
        .accessibilityElement(children: .contain)
    }

    private func guardrails(_ gov: NJSON) -> some View {
        let bypass = NBypass.read(gov["unapprovedHighRiskActions"])
        let coverage = NMeasure(gov["auditCoveragePercent"])
        let observed = NGovernance.observedShare(gov["autonomyDistribution"])
        let hot = NGovernance.highRiskShare(gov["riskDistribution"])
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("حواجز القرار", "Guardrails"), meta: say("مشتقّة من بياناتك", "derived from your data"), symbol: "checkmark.shield")
            NahjStatGrid(minimum: 140) {
                guardTile("doc.badge.gearshape", gov["policiesActive"], say("سياسات سارية", "Active policies"))
                guardTile("person.badge.shield.checkmark", gov["humanGates"], say("بوابات بشرية", "Human gates"))
                guardTile("key.fill", gov["killSwitchesActive"], say("مفاتيح إيقاف مفعّلة", "Kill switches"))
                guardTile("hand.raised.fill", gov["interceptedActions"], say("إجراءات اعتُرضت", "Intercepted"))
                guardTile("checkmark.shield", gov["approvalsPending"], say("موافقات معلّقة", "Pending approvals"))
            }
            bypassLine(bypass, basis: gov["unapprovedHighRiskActions"]["basis"].string)
            NahjBar(label: say("تغطية الأثر", "Audit coverage"), value: Int(coverage.value ?? 0), total: 100, tint: KitTheme.success, valueText: coverage.text(suffix: "%"))
            NahjBar(label: say("مهارات تحت الملاحظة (المستويات 0–2)", "Under observation (L0–L2)"), value: observed, total: 100, tint: KitTheme.info, valueText: "\(observed)%")
            NahjBar(label: say("مهارات عالية الخطورة", "High-risk skills"), value: hot, total: 100, tint: hot > 0 ? KitTheme.warning : KitTheme.success, valueText: "\(hot)%")
            if gov.isNull {
                NahjBanner(message: say("تعذّر قراءة أرقام الحوكمة من الخادم.", "Could not read governance figures."), tone: KitTheme.warning, symbol: "info.circle.fill")
            }
        }
        .kitCard()
    }

    private func guardTile(_ symbol: String, _ m: NJSON, _ label: String) -> some View {
        let measure = NMeasure(m)
        return NahjMeasureTile(symbol: symbol, value: measure.text(), label: label, basis: m.isNull ? nil : measure.basis, sample: measure.sampleSize, tint: KitTheme.accent)
    }

    /// Three states, never two: found, none, or not measured (an unread figure is not «no bypasses»).
    private func bypassLine(_ b: NBypass, basis: String?) -> some View {
        let tint: Color, symbol: String, title: String, detail: String
        switch b {
        case .found(let n):
            tint = KitTheme.danger; symbol = "exclamationmark.shield.fill"
            title = ar ? "\(n) إجراء عالي الخطورة بلا موافقة مقابلة" : "\(n) high-risk actions without approval"
            detail = NWords.measureBasis(basis, arabic: ar)
        case .none:
            tint = KitTheme.success; symbol = "checkmark.shield.fill"
            title = say("لا تجاوزات", "No bypasses"); detail = NWords.measureBasis(basis, arabic: ar)
        case .unmeasured:
            tint = KitTheme.textSecondary; symbol = "info.circle.fill"
            title = say("لم يُقَس", "Not measured")
            detail = say("تعذّرت قراءة أرقام الحوكمة — فلا يُقال إن لا تجاوزات، لأن البحث لم يجرِ.", "Governance figures could not be read, so no claim is made.")
        }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(b == .unmeasured ? KitTheme.textPrimary : tint)
                if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func ladder(_ dist: NJSON) -> some View {
        let counts = NGovernance.ladder(dist)
        let total = counts.reduce(0, +)
        if total > 0 {
            VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                NahjSectionTitle(title: say("أين تقف مهاراتك على سُلّم الاستقلالية", "Where your skills sit on the ladder"),
                                 meta: say("\(total) مهارة", "\(total) skills"), symbol: "stairs")
                Chart(Array(counts.enumerated()), id: \.offset) { level, count in
                    BarMark(x: .value("level", "L\(level)"), y: .value("skills", count))
                        .foregroundStyle(count > 0 ? KitTheme.accent : KitTheme.separator)
                        .cornerRadius(5)
                        .annotation(position: .top) { Text("\(count)").font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(KitTheme.textSecondary) }
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let key = value.as(String.self), let n = Int(key.dropFirst()) {
                                VStack(spacing: 0) {
                                    Text(ar ? "\(n)" : key).font(.caption2.weight(.bold))
                                    if ar { Text(NWords.ladder(n, arabic: true)).font(.system(size: 9)) }
                                }
                            }
                        }
                    }
                }
                .frame(height: 170)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(counts.enumerated().map { "\(NWords.ladder($0.offset, arabic: ar)) L\($0.offset): \($0.element)" }.joined(separator: "، "))
            }
            .kitCard()
        }
    }

    private func policiesCard(_ policies: [NJSON]) -> some View {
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

// MARK: - السجل (GET /api/audit — the server answers newest first)

struct NahjAuditScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @State private var kind: NAuditKind = .all
    @State private var query = ""
    @State private var shown = 40
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("السجل", "Audit"), read: .audit) { json in
            let all = json["audit"]["auditEvents"].array
            if all.isEmpty {
                KitEmptyView(symbol: "clock.arrow.circlepath", title: say("السجل فارغ", "The log is empty"),
                             message: say("كل ما يفعله نهج والفريق يُسجَّل هنا.", "Everything Nahj and your team do is recorded here."))
            } else {
                let list = NAudit.filter(all, kind: kind, query: query)
                NahjPage {
                    NahjHeading(eyebrow: say("السجل والأدلة", "AUDIT / EVIDENCE"), title: say("كل خطوة لها أثر.", "Every step leaves evidence."),
                                hint: say("من فعل ماذا، بأي سياسة، وعلى أي مصدر.", "Who did what, under which policy and source."))
                    heat(list)
                    kinds(NAudit.counts(all))
                    searchField
                    timeline(list)
                }
            }
        }
    }

    @ViewBuilder
    private func heat(_ list: [NJSON]) -> some View {
        let days = NAudit.heat(list, arabic: ar)
        if days.count > 1 {
            VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                NahjHeatStrip(title: say("الأحداث لكل يوم", "Events per day"), values: days.map(\.all), labels: days.map(\.label), tint: KitTheme.accent)
                NahjHeatStrip(title: say("عالية وحرجة الخطورة", "High and critical risk"), values: days.map(\.risky), labels: days.map(\.label), tint: KitTheme.danger)
            }
            .kitCard()
        }
    }

    private func symbol(_ k: NAuditKind) -> String {
        switch k { case .all: return "list.bullet"; case .ai: return "sparkles"; case .human: return "person.fill"; case .system: return "point.3.connected.trianglepath.dotted"; case .risk: return "exclamationmark.shield.fill" }
    }

    private func kinds(_ counts: [NAuditKind: Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(NAuditKind.allCases) { k in
                    let on = kind == k
                    Button {
                        KitHaptics.select()
                        withAnimation(KitMotion.quick) { kind = k; shown = 40 }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: symbol(k)).font(.caption.weight(.bold))
                            Text(k.title(arabic: ar)).font(.subheadline.weight(.semibold))
                            Text("\(counts[k] ?? 0)").font(.caption.monospacedDigit())
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Capsule().fill(on ? Color.white.opacity(0.25) : KitTheme.separator.opacity(0.6)))
                        }
                        .foregroundStyle(on ? Color.white : KitTheme.textPrimary)
                        .padding(.horizontal, 12).frame(minHeight: 40)
                        .background(Capsule().fill(on ? (k == .risk ? KitTheme.danger : KitTheme.brand) : KitTheme.surface))
                        .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: on ? 0 : 0.5))
                    }
                    .buttonStyle(KitPress())
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityLabel(say("تصفية حسب الفاعل", "Filter by actor"))
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(KitTheme.textSecondary).accessibilityHidden(true)
            TextField(say("ابحث في الأثر...", "Search evidence..."), text: $query)
                .autocorrectionDisabled()
                .onChange(of: query) { _ in shown = 40 }
                .accessibilityLabel(say("ابحث في السجل", "Search the audit trail"))
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(KitTheme.textSecondary) }
                    .buttonStyle(.plain).accessibilityLabel(say("مسح", "Clear"))
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 44)
        .background(KitTheme.surface, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 0.5))
    }

    @ViewBuilder
    private func timeline(_ list: [NJSON]) -> some View {
        let runs = NAudit.dayRuns(list, arabic: ar)
        if list.isEmpty {
            Text(say("لا أثر يطابق بحثك.", "No evidence matches your search.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
        }
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(Array(list.prefix(shown).enumerated()), id: \.offset) { i, e in
                if let run = runs[i] { dayHeader(run) }
                event(e)
            }
            if list.count > shown {
                let left = list.count - shown
                NahjSecondaryButton(title: ar ? "عرض المزيد (\(min(40, left)) من \(left) متبقية)" : "Show more (\(min(40, left)) of \(left) left)") { shown += 40 }
            }
        }
    }

    private func dayHeader(_ run: NAuditDay) -> some View {
        HStack(spacing: 8) {
            Text(run.day).font(.footnote.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
            HStack(spacing: 3) {
                ForEach(Array(run.risks.prefix(24).enumerated()), id: \.offset) { _, r in
                    Circle().fill(riskTint(r)).frame(width: 6, height: 6)
                }
            }
            .accessibilityHidden(true)
            Spacer()
            Text("\(run.count)").font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary)
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func event(_ e: NJSON) -> some View {
        let actorType = e["actorType"].string ?? ""
        let risky = NAudit.isRisky(e)
        let symbol = actorType == "ai" ? "sparkles" : actorType == "human" ? "person.fill" : risky ? "exclamationmark.shield.fill" : "point.3.connected.trianglepath.dotted"
        let tint = risky ? KitTheme.danger : e["status"].string == "intercepted" ? KitTheme.danger : e["status"].string == "warning" ? KitTheme.warning : KitTheme.accent
        let meta = [NWords.stamp(e["timestamp"].string, arabic: ar), NWords.actor(e["actorName"].string, arabic: ar), NLabels.risk(e["risk"].string ?? "low", arabic: ar)]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let record = e["record"]
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                .frame(width: 30, height: 30).background(Circle().fill(tint.opacity(0.14))).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(NWords.action(e["action"].string, arabic: ar)).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                Text(meta).font(.caption).foregroundStyle(KitTheme.textSecondary)
                if let d = e["details"].string { Text(NLabels.dataText(d, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textPrimary).fixedSize(horizontal: false, vertical: true) }
                if let name = record["skill"]["name"].string {
                    Text(ar ? "المهارة: \(NLabels.dataText(name, arabic: true)) — v\(record["skill"]["version"].int ?? 1)" : "Skill: \(name) — v\(record["skill"]["version"].int ?? 1)")
                        .font(.caption).foregroundStyle(KitTheme.textSecondary)
                }
                if let who = record["review"]["signedOffBy"].string {
                    let stats = record["review"]["stats"]
                    Text(ar ? "وقّع: \(who) · نجاح التدرّب \(stats["passRate"].string ?? "—")% · توافق قرار نهج مع الموظف \(stats["shadowAgreement"].string ?? "—")%"
                            : "Signed off by \(who) · practice \(stats["passRate"].string ?? "—")% · shadow \(stats["shadowAgreement"].string ?? "—")%")
                        .font(.caption).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    if let code = e["policyCode"].string { NahjPill(text: NLabels.reason(code, arabic: ar), tint: KitTheme.warning) }
                    if let prov = e["provenance"].string { NahjPill(text: NLabels.provenance(prov, arabic: ar), tint: KitTheme.info).lineLimit(1) }
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard(padding: KitTheme.Space.m)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - الأثر (GET /api/analytics)

private struct NahjDayPoint: Identifiable {
    let id: String
    let label: String
    let short: String
    let events: Int
}

struct NahjAnalyticsScreen: View {
    @ObservedObject private var native = NahjNative.shared
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("الأثر", "Impact"), read: .analytics) { json in
            let a = json["analytics"]
            NahjPage {
                NahjHeading(eyebrow: say("الأثر والعائد", "IMPACT / ROI"), title: say("الأثر، لا عدد الرسائل.", "Measure outcomes, not messages."),
                            hint: say("كل رقم هنا مشتقّ من عمل مؤسستك. وما لا يمكن اشتقاقه يُقال إنه غير مقيس — لا يُملأ برقم.",
                                      "Every number is derived from your own work. What cannot be derived is reported as unmeasured."))
                hero(a["kpis"])
                metrics(a["kpis"], a["evidence"])
                week(a["trend"])
                risk(a["riskDistribution"])
                topSkills(a["topSkillsByUsage"].array)
            }
        }
    }

    private func pct(_ v: NJSON) -> String { v.double.map { NNumbers.plain($0) + "%" } ?? "—" }

    private func hero(_ k: NJSON) -> some View {
        VStack(spacing: KitTheme.Space.m) {
            NahjRing(value: k["automationRatePercent"].double, size: 168, stroke: 12, sublabel: say("أتمتة", "automation"),
                     accessibilityText: (ar ? "نسبة الأتمتة " : "Automation rate ") + pct(k["automationRatePercent"]))
            Text(say("منذ الاعتماد", "SINCE ADOPTION")).font(.caption.weight(.heavy)).foregroundStyle(KitTheme.accent)
            Text("\(k["totalTasksCompleted"].int ?? 0)").font(KitTheme.number(.largeTitle))
            Text(say("مرة تنفيذ موثّقة", "recorded executions")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            Label(NNumbers.hours(k["totalHoursSaved"].double ?? 0, arabic: ar), systemImage: "clock").font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.success)
            HStack(spacing: 8) {
                badge("arrow.up.right", say("أتمتة", "Automation"), pct(k["automationRatePercent"]))
                badge("checkmark.shield", say("توافق مع الموظف", "Shadow"), pct(k["shadowMatchRatePercent"]))
                badge("arrow.down.right", say("خطأ", "Errors"), pct(k["errorRatePercent"]))
            }
        }
        .frame(maxWidth: .infinity)
        .kitCard()
    }

    private func badge(_ symbol: String, _ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(KitTheme.accent)
            Text(value).font(.subheadline.monospacedDigit().weight(.bold))
            Text(label).font(.caption2).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func metrics(_ k: NJSON, _ ev: NJSON) -> some View {
        NahjStatGrid(minimum: 150) {
            tile("gauge.with.dots.needle.67percent", pct(k["institutionalCoverageScore"]), say("تشغيل المهارات", "Activation"), ev["activationRatePercent"])
            tile("clock", k["avgProcessDurationMin"].double.map { NNumbers.plain($0) + (ar ? " د" : "m") } ?? "—", say("مدة العملية", "Duration"), ev["avgProcessDurationMin"])
            tile("hand.raised", pct(k["humanTakeoverPercent"]), say("استلام بشري", "Takeover"), ev["humanTakeoverPercent"])
            tile("checkmark.circle", pct(k["shadowMatchRatePercent"]), say("توافق قرار نهج مع الموظف", "Shadow match"), ev["shadowMatchRatePercent"])
        }
    }

    private func tile(_ symbol: String, _ value: String, _ label: String, _ m: NJSON) -> some View {
        let measure = NMeasure(m)
        return NahjMeasureTile(symbol: symbol, value: value, label: label, basis: m.isNull ? nil : measure.basis, sample: measure.sampleSize)
    }

    @ViewBuilder
    private func week(_ trend: NJSON) -> some View {
        let available = trend["available"].bool == true
        let points = trend["points"].array.map { p in
            NahjDayPoint(id: p["day"].string ?? UUID().uuidString,
                         label: NWords.weekday(day: p["day"].string ?? "", fallback: p["label"].string ?? "", arabic: ar),
                         short: NWords.weekday(day: p["day"].string ?? "", fallback: p["label"].string ?? "", arabic: ar, short: true),
                         events: p["events"].int ?? 0)
        }
        let peak = points.map(\.events).max() ?? 0
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("نبض الأسبوع", "Week pulse"), meta: available ? say("من سجلّ التدقيق", "from the audit trail") : nil, symbol: "waveform.path.ecg")
            if available && !points.isEmpty {
                Chart(points) { p in
                    BarMark(x: .value("day", p.id), y: .value("events", p.events))
                        .foregroundStyle(p.events == peak && peak > 0 ? KitTheme.accent : KitTheme.accent.opacity(0.45))
                        .cornerRadius(6)
                        .annotation(position: .top) { Text("\(p.events)").font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(KitTheme.textSecondary) }
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let id = value.as(String.self), let p = points.first(where: { $0.id == id }) { Text(p.short).font(.caption2) }
                        }
                    }
                }
                .frame(height: 190)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(points.map { "\($0.label): \($0.events) " + say("حدث", "events") }.joined(separator: "، "))
                HStack {
                    Text((ar ? "الأعلى: " : "Peak: ") + "\(peak)").font(.caption.weight(.semibold))
                    Spacer()
                    Text(say("أحداث التدقيق في اليوم", "Audit events per day")).font(.caption)
                }
                .foregroundStyle(KitTheme.textSecondary)
            } else {
                NahjBanner(message: NWords.trendReason(trend["reason"].string, arabic: ar).isEmpty ? say("لا بيانات كافية بعد.", "Not enough data yet.")
                                                                                                    : NWords.trendReason(trend["reason"].string, arabic: ar),
                           tone: KitTheme.textSecondary, symbol: "info.circle.fill")
            }
        }
        .kitCard()
    }

    private func risk(_ r: NJSON) -> some View {
        let levels: [(String, Int, Color)] = [("low", r["low"].int ?? 0, KitTheme.success), ("medium", r["medium"].int ?? 0, KitTheme.warning),
                                              ("high", r["high"].int ?? 0, KitTheme.danger), ("critical", r["critical"].int ?? 0, Color(red: 0.55, green: 0.08, blue: 0.1))]
        let total = r["total"].int ?? levels.map(\.1).reduce(0, +)
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("توزيع المخاطر", "Risk distribution"), meta: say("\(total) مهارة", "\(total) skills"), symbol: "chart.bar.xaxis")
            if total > 0 {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(levels.filter { $0.1 > 0 }, id: \.0) { l in
                            Text("\(l.1)").font(.caption2.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                                .frame(width: max(18, (g.size.width - 6) * CGFloat(l.1) / CGFloat(total)), height: 24)
                                .background(l.2, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                }
                .frame(height: 24)
                .accessibilityHidden(true)
                ForEach(levels, id: \.0) { l in
                    HStack(spacing: 8) {
                        Circle().fill(l.2).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(NLabels.risk(l.0, arabic: ar)).font(.footnote)
                        Spacer()
                        Text("\(l.1)").font(.footnote.monospacedDigit().weight(.semibold))
                        Text("\(Int((Double(l.1) / Double(total) * 100).rounded()))%").font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary).frame(minWidth: 40, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text(say("لا مهارات موثّقة بعد.", "No codified skills yet.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            }
        }
        .kitCard()
    }

    private func topSkills(_ all: [NJSON]) -> some View {
        let top = Array(all.prefix(5))
        let maxUse = max(1, top.compactMap { $0["usageCount"].int }.max() ?? 1)
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("أكثر المهارات أثرًا", "Top skills"), symbol: "chart.bar.fill")
            if top.isEmpty { Text(say("لا مهارات بعد.", "No skills yet.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
            ForEach(Array(top.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .center, spacing: 10) {
                    Text("\(i + 1)").font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(KitTheme.accent)
                        .frame(width: 28, height: 28).background(Circle().fill(KitTheme.accent.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 4) {
                        NahjBar(label: NLabels.dataText(s["name"].string, arabic: ar), value: s["usageCount"].int ?? 0, total: maxUse,
                                valueText: "\(s["usageCount"].int ?? 0) · " + NNumbers.hours(s["hoursSaved"].double ?? 0, arabic: ar))
                    }
                    Text(pct(s["successRate"])).font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(KitTheme.success)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .kitCard()
    }
}

// MARK: - الربط (GET /api/connections, /api/firebase/status; POST /api/connections/:id/test, /api/firebase/sync)

struct NahjConnectionsScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @StateObject private var act = NahjActionModel()
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjReadScaffold(title: say("الربط", "Connections"), read: .connections) { json in
            let list = json["connections"]["connectors"].array
            NahjPage {
                NahjHeading(eyebrow: say("الربط", "CONNECTIONS"), title: say("ما هو موصولٌ فعلاً، وما هو محاكاة.", "What is actually wired, and what is simulated."))
                NahjNoticeView(notice: act.notice)
                cloudCard(json["firebase"]["status"], read: !json["firebase"].isNull)
                connectors(list)
            }
        }
    }

    private func cloudCard(_ cloud: NJSON, read: Bool) -> some View {
        let connected = cloud["connected"].bool == true
        let demo = native.demo
        let state = !read ? say("تعذّرت قراءة الحالة", "State unavailable") : connected ? say("وصلةٌ قائمة", "Link established") : say("غير موصولة", "Not connected")
        let last: String = {
            guard !demo, let d = NDates.parse(cloud["lastSyncTime"].string) else { return say("لا شيء", "none") }
            let f = DateFormatter(); f.locale = KitConfig.locale(english: !ar); f.dateStyle = .medium; f.timeStyle = .short
            return f.string(from: d)
        }()
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack(spacing: 10) {
                Image(systemName: "icloud.fill").font(.title2).foregroundStyle(connected ? KitTheme.accent : KitTheme.textSecondary)
                    .frame(width: 44, height: 44).background(Circle().fill((connected ? KitTheme.accent : KitTheme.textSecondary).opacity(0.14)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(say("المرآة السحابية", "Cloud mirror (Firestore)")).font(KitTheme.headline())
                    HStack(spacing: 6) {
                        Circle().fill(connected ? KitTheme.success : KitTheme.textSecondary).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(state).font(.caption.weight(.semibold)).foregroundStyle(connected ? KitTheme.success : KitTheme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Text(demo ? say("في العرض التجريبي لا تُرفع أي نسخة إلى سحابة: كل ما تراه محفوظ في ذاكرة جلستك وحدها ويزول بزوالها.",
                            "In the demo nothing is copied to any cloud: everything you see lives in your own session memory and disappears with it.")
                      : say("مصدر الحقيقة هو مخزن المحرّك المحلي؛ وهذه نسخةٌ اختيارية تُرفع إليها. وإن لم تُضبط بيانات المشروع أو رفضت قواعد الأمان الكتابة، لا تُكتب نسخة — ويُقال ذلك هنا.",
                            "The local engine store is the source of truth; this is an optional copy. If the project is unconfigured or security rules reject the write, nothing is copied — and that is said here."))
                .font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Label((ar ? "المشروع: " : "Project: ") + (demo ? say("صندوق العرض (معزول)", "Demo sandbox (isolated)") : cloud["projectId"].string ?? say("غير مضبوط", "unset")),
                      systemImage: "server.rack")
                Label((ar ? "آخر مزامنة ناجحة: " : "Last successful sync: ") + last, systemImage: "arrow.triangle.2.circlepath")
            }
            .font(.caption).foregroundStyle(KitTheme.textSecondary)
            if !demo, let err = cloud["error"].string {
                NahjBanner(message: err, tone: KitTheme.warning, symbol: "exclamationmark.triangle.fill")
            }
            if !demo {
                NahjSecondaryButton(title: act.busy == "sync" ? say("جارٍ المحاولة...", "Trying...") : say("جرّب رفع نسخة", "Try a cloud copy"),
                                    symbol: "arrow.triangle.2.circlepath", busy: act.busy == "sync", disabled: act.busy != nil) {
                    KitHaptics.select()
                    Task { await sync() }
                }
            }
        }
        .kitCard()
    }

    private func typeSymbol(_ t: String?) -> String {
        switch t ?? "" {
        case "database": return "cylinder.split.1x2"
        case "sis", "system_sis": return "doc.text.magnifyingglass"
        case "calendar": return "calendar"
        case "payment": return "dollarsign.circle"
        case "crm": return "person.3"
        case "storage": return "externaldrive"
        case "whatsapp": return "message"
        case "cloud": return "cloud"
        default: return "powerplug"
        }
    }

    @ViewBuilder
    private func connectors(_ list: [NJSON]) -> some View {
        let simulated = list.filter { $0["mode"].string != "live" }.count
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("الموصلات", "Connectors"),
                             meta: ar ? "\(simulated) محاكاة من \(list.count)" : "\(simulated) simulated of \(list.count)", symbol: "powerplug")
            if list.isEmpty { Text(say("لا وصلات بعد.", "No connections yet.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
            if simulated > 0 {
                NahjBanner(message: say("المحاكاة: لا يخرج منها طلب شبكة، والأرقام للعرض.", "Simulated: no network calls; figures are illustrative."),
                           tone: KitTheme.info, symbol: "bolt.fill")
            }
            ForEach(list, id: \.self) { c in connectorRow(c) }
        }
        .kitCard()
    }

    private func connectorRow(_ c: NJSON) -> some View {
        let id = c["id"].string ?? ""
        let status = c["status"].string
        let live = c["mode"].string == "live"
        let tint = status == "healthy" ? KitTheme.success : status == "degraded" ? KitTheme.warning : KitTheme.textSecondary
        let testing = act.busy == "test:" + id
        return HStack(alignment: .center, spacing: 10) {
            Image(systemName: typeSymbol(c["type"].string)).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                .frame(width: 34, height: 34).background(Circle().fill(tint.opacity(0.14))).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(NLabels.dataText(c["name"].string, arabic: ar)).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                    if !live { NahjPill(text: say("محاكاة", "Simulated"), tint: KitTheme.info) }
                }
                Text([NWords.connectorType(c["type"].string, arabic: ar), NWords.sync(c["lastSync"].string, arabic: ar)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                Text(NMore.connectorStatus(status, arabic: ar)).font(.caption.weight(.semibold)).foregroundStyle(tint)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Button {
                KitHaptics.select()
                Task { await test(id) }
            } label: {
                Group {
                    if testing { ProgressView() } else { Image(systemName: "arrow.clockwise").font(.subheadline.weight(.semibold)) }
                }
                .frame(width: 44, height: 44)
                .background(Circle().fill(KitTheme.accent.opacity(0.1)))
            }
            .buttonStyle(KitPress())
            .foregroundStyle(KitTheme.accent)
            .disabled(act.busy != nil || id.isEmpty)
            .accessibilityLabel(say("فحص", "Test") + " " + NLabels.dataText(c["name"].string, arabic: ar))
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func test(_ id: String) async {
        guard let a = await act.post("test:" + id, "/api/connections/" + NahjPath.segment(id) + "/test") else { return }
        act.tell(a["simulated"].bool == true ? say("فحصٌ محاكى — لم يُطرق أي نظام خارجي، فالوصلة غير مبنية بعد", "Simulated check — no external system was contacted")
                                             : say("الاتصال سليم", "Connection healthy"))
    }

    private func sync() async {
        guard let a = await act.post("sync", "/api/firebase/sync") else { return }
        if a["success"].bool == true {
            let n = a["count"].int ?? 0
            act.tell(ar ? "تمت مزامنة \(n) عنصراً إلى المرآة السحابية" : "Synced \(n) entities to the cloud mirror")
        } else {
            act.tell(a["reason"].string ?? say("تعذّرت المزامنة — لم يُكتب أي عنصر.", "Sync failed — nothing was written."), failed: true)
        }
    }
}

// MARK: - الأشخاص (GET /api/people/coverage, /api/work; POST /api/skills/:id/backup)

struct NahjPeopleScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @StateObject private var act = NahjActionModel()
    @State private var drafts: [String: String] = [:]
    @State private var absent: String?
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }
    /// The page's `canAssign`: admin, owner or manager (the server judges again).
    private var canAssign: Bool { ["owner", "admin", "manager"].contains(native.role ?? "") }

    var body: some View {
        NahjReadScaffold(title: say("الأشخاص", "People"), read: .people) { json in
            let cov = json["people"]["coverage"]
            let grid = NPeopleGrid(coverage: cov)
            NahjPage {
                NahjHeading(eyebrow: say("الأشخاص / الاعتماد", "PEOPLE / COVERAGE"),
                            title: say("لو غاب أحدهم غداً، من يعرف كيف يُنجَز عمله؟", "If someone is out tomorrow, who knows how to do their work?"),
                            hint: say("كل إجراءٍ يحمله شخصٌ واحد مخاطرة. أسند زميلاً بديلاً لكل مهارة، وتابع الغطاء يوماً بيوم.",
                                      "Every procedure held by one person is a risk. Assign a backup for each skill and track coverage over time."))
                NahjNoticeView(notice: act.notice)
                scoreCard(cov)
                singlePoints(cov["singlePoints"].array)
                if !grid.names.isEmpty && !grid.skills.isEmpty {
                    absenceCard(grid, work: json["work"]["workItems"].array, workLoaded: !json["work"].isNull)
                    matrix(grid)
                }
                peopleList(cov["people"].array)
            }
        }
    }

    private func scoreCard(_ cov: NJSON) -> some View {
        let total = cov["total"].int ?? 0, covered = cov["covered"].int ?? 0
        let score = cov["score"].double
        let history = cov["history"].array
        return VStack(spacing: KitTheme.Space.m) {
            NahjRing(value: total > 0 ? Double(covered) : nil, max: Double(max(1, total)), size: 150, stroke: 10,
                     label: score.map { NNumbers.plain($0) + "%" } ?? "—", sublabel: say("غطاء المعرفة", "Knowledge coverage"), tint: KitTheme.success,
                     accessibilityText: ar ? "\(covered) من \(total) مهارة لها أكثر من شخص" : "\(covered) of \(total) skills covered")
            Text(ar ? "\(covered) من \(total) مهارة لها أكثر من شخص" : "\(covered) of \(total) skills have more than one person")
                .font(.footnote).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
            if history.count > 1 {
                let first = history.first?["score"].double ?? 0, last = history.last?["score"].double ?? 0
                Chart(Array(history.enumerated()), id: \.offset) { i, p in
                    LineMark(x: .value("day", i), y: .value("score", p["score"].double ?? 0))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(KitTheme.success)
                    AreaMark(x: .value("day", i), y: .value("score", p["score"].double ?? 0))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [KitTheme.success.opacity(0.25), KitTheme.success.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 70)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ar ? "تطوّر الغطاء من \(NNumbers.plain(first))% إلى \(NNumbers.plain(last))%" : "Coverage from \(NNumbers.plain(first))% to \(NNumbers.plain(last))%")
                Text(ar ? "آخر \(history.count) يوماً" : "Last \(history.count) days").font(.caption).foregroundStyle(KitTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .kitCard()
    }

    private func singlePoints(_ points: [NJSON]) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("مهارات يحملها شخص واحد", "Skills held by one person"), meta: "\(points.count)", symbol: "exclamationmark.triangle")
            if points.isEmpty {
                Text(say("لا مهارة تعتمد على شخص واحد.", "No skill depends on a single person.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            }
            ForEach(points, id: \.self) { p in
                let id = p["id"].string ?? ""
                VStack(alignment: .leading, spacing: 8) {
                    NahjRow(symbol: "exclamationmark.triangle.fill", tint: KitTheme.warning,
                            title: NLabels.dataText(p["name"].string, arabic: ar),
                            subtitle: (ar ? "يحملها: " : "Held by: ") + NLabels.dataText(p["ownerName"].string, arabic: ar)) {
                        NahjPill(text: NMore.level(p["autonomyLevel"].int))
                    }
                    if canAssign && !id.isEmpty { backupForm(id) }
                }
                .padding(.vertical, 4)
            }
        }
        .kitCard()
    }

    private func backupForm(_ skillID: String) -> some View {
        let text = Binding(get: { drafts[skillID] ?? "" }, set: { drafts[skillID] = String($0.prefix(80)) })
        let busy = act.busy == "backup:" + skillID
        return HStack(spacing: 8) {
            TextField(say("اسم الزميل", "Colleague name"), text: text)
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
                .accessibilityLabel(say("زميل بديل", "Backup colleague"))
                .submitLabel(.done)
                .onSubmit { Task { await assign(skillID) } }
            Button {
                KitHaptics.select()
                Task { await assign(skillID) }
            } label: {
                HStack(spacing: 6) {
                    if busy { ProgressView().tint(.white) } else { Image(systemName: "person.badge.plus") }
                    Text(say("أسند", "Assign"))
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(KitTheme.brand.opacity(NPeopleGrid.backupBody(name: text.wrappedValue) == nil ? 0.4 : 1),
                            in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
            }
            .buttonStyle(KitPress())
            .disabled(act.busy != nil || NPeopleGrid.backupBody(name: text.wrappedValue) == nil)
        }
    }

    private func assign(_ skillID: String) async {
        guard let body = NPeopleGrid.backupBody(name: drafts[skillID] ?? "") else { return }
        guard let a = await act.post("backup:" + skillID, "/api/skills/" + NahjPath.segment(skillID) + "/backup", json: body) else { return }
        drafts[skillID] = nil
        act.tell(NLabels.dataText(a["message"].string, arabic: ar).isEmpty ? say("تم الإسناد.", "Backup assigned.") : NLabels.dataText(a["message"].string, arabic: ar))
    }

    private func absenceCard(_ grid: NPeopleGrid, work: [NJSON], workLoaded: Bool) -> some View {
        let impact = absent.map { grid.absence(of: $0, work: work) }
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "calendar.badge.minus").font(.title3).foregroundStyle(KitTheme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(say("يومٌ غائب", "A day absent")).font(KitTheme.headline())
                    Text(say("محاكاة للقراءة فقط — لا تغيّر شيئاً. اختر موظفاً لترى ما يتوقف لو غاب غداً.",
                             "Read-only simulation — changes nothing. Pick someone to see what would stall if they were out tomorrow."))
                        .font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if absent != nil {
                    Button { withAnimation(KitMotion.quick) { absent = nil } } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(KitTheme.textSecondary) }
                        .buttonStyle(.plain).frame(minWidth: 44, minHeight: 44).accessibilityLabel(say("إنهاء المحاكاة", "End simulation"))
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(grid.names, id: \.self) { p in
                        let on = absent == p
                        Button { KitHaptics.select(); withAnimation(KitMotion.quick) { absent = on ? nil : p } } label: {
                            Text(p).font(.subheadline.weight(.semibold)).foregroundStyle(on ? Color.white : KitTheme.textPrimary)
                                .padding(.horizontal, 12).frame(minHeight: 40)
                                .background(Capsule().fill(on ? KitTheme.brand : KitTheme.surfaceRaised))
                        }
                        .buttonStyle(KitPress())
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            if let absent, let impact {
                HStack(spacing: 8) {
                    figure("\(impact.stalled.count)", say("مهارة تتوقف", "skills stall"), hot: !impact.stalled.isEmpty)
                    figure(workLoaded ? "\(impact.stoppedCases)" : "—", say("حالة عمل تتوقف", "cases stop"), hot: impact.stoppedCases > 0)
                    figure("\(impact.carried.count)", say("يحملها زميل", "carried by a colleague"), hot: false)
                }
                if impact.stalled.isEmpty {
                    Text(ar ? "لا مهارة تتوقف بغياب \(absent) — كل ما يحمله له بديل." : "Nothing stalls without \(absent) — everything has a backup.")
                        .font(.footnote).foregroundStyle(KitTheme.success)
                } else {
                    ForEach(impact.stalled, id: \.id) { s in
                        Label(NLabels.dataText(s.name, arabic: ar), systemImage: "nosign").font(.footnote).foregroundStyle(KitTheme.danger)
                    }
                }
            }
        }
        .kitCard()
    }

    private func figure(_ value: String, _ label: String, hot: Bool) -> some View {
        VStack(spacing: 2) {
            Text(value).font(KitTheme.number(.title3)).foregroundStyle(hot ? KitTheme.danger : KitTheme.textPrimary)
            Text(label).font(.caption2).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background((hot ? KitTheme.danger : KitTheme.separator).opacity(0.1), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func cellWord(_ c: NPeopleGrid.Cell) -> String {
        switch c {
        case .covered: return say("يحملها ومغطّاة", "Holds, covered")
        case .sole: return say("يحملها وحده", "Sole holder")
        case .backup: return say("يحملها احتياطاً", "Backup holder")
        case .none: return say("لا يحملها", "Does not hold")
        }
    }

    private func matrix(_ grid: NPeopleGrid) -> some View {
        let stalled = Set(absent.map { grid.absence(of: $0, work: []).stalled.map(\.id) } ?? [])
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("من يحمل ماذا", "Who holds what"), symbol: "tablecells")
            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .center, horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        ForEach(grid.skills, id: \.id) { s in
                            Text(NLabels.dataText(s.name, arabic: ar)).font(.caption2.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                                .lineLimit(3).multilineTextAlignment(.center).frame(width: 78)
                        }
                    }
                    ForEach(grid.names, id: \.self) { person in
                        GridRow {
                            Button { KitHaptics.select(); withAnimation(KitMotion.quick) { absent = absent == person ? nil : person } } label: {
                                Text(person).font(.footnote.weight(.semibold)).foregroundStyle(absent == person ? KitTheme.danger : KitTheme.textPrimary)
                                    .lineLimit(2).frame(width: 96, alignment: .leading).frame(minHeight: 36)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(say("محاكاة غيابه (قراءة فقط)", "Simulate their absence (read-only)"))
                            ForEach(grid.skills, id: \.id) { s in
                                let c = grid.cell(person: person, skill: s.id)
                                let symbol = c == .sole ? "exclamationmark.triangle.fill" : (c == .none ? "circle" : "circle.fill")
                                let tint = c == .sole ? KitTheme.warning : c == .none ? KitTheme.separator : KitTheme.success
                                Image(systemName: symbol).foregroundStyle(tint).font(.footnote)
                                    .frame(width: 78, height: 32)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(stalled.contains(s.id) ? KitTheme.danger.opacity(0.12) : Color.clear))
                                    .opacity(absent == person ? 0.4 : 1)
                                    .accessibilityLabel("\(person)، \(NLabels.dataText(s.name, arabic: ar)): \(cellWord(c))")
                            }
                        }
                    }
                }
                .padding(.bottom, 6)
            }
            HStack(spacing: 12) {
                Label(cellWord(.covered), systemImage: "circle.fill").foregroundStyle(KitTheme.success)
                Label(cellWord(.sole), systemImage: "exclamationmark.triangle.fill").foregroundStyle(KitTheme.warning)
                Label(cellWord(.none), systemImage: "circle").foregroundStyle(KitTheme.textSecondary)
            }
            .font(.caption2)
            .accessibilityHidden(true)
        }
        .kitCard()
    }

    private func peopleList(_ people: [NJSON]) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("الأشخاص", "People"), meta: "\(people.count)", symbol: "person.2")
            ForEach(people, id: \.self) { p in
                let sole = p["soleSkills"].int ?? 0, n = p["skills"].array.count
                NahjRow(symbol: "person.crop.circle", tint: sole > 0 ? KitTheme.warning : KitTheme.success, title: NLabels.dataText(p["name"].string, arabic: ar),
                        subtitle: sole > 0 ? (ar ? "يحمل وحده \(sole) من \(n)" : "Sole holder of \(sole) of \(n)")
                                           : (ar ? "\(n) مهارة، كلها مغطّاة" : "\(n) skills, all covered")) { EmptyView() }
            }
        }
        .kitCard()
    }
}

// MARK: - النشاط (GET /api/sectors — applying a pack stays on the page, behind its explicit confirmation)

struct NahjSectorsScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @EnvironmentObject private var actions: NahjHostActions
    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }
    private var canApply: Bool { ["owner", "admin"].contains(native.role ?? "") }

    var body: some View {
        NahjReadScaffold(title: say("النشاط", "Sector"), read: .sectors) { json in
            let list = json["sectors"]["sectors"].array
            let current = json["sectors"]["current"].string
            let channel = json["sectors"]["channel"]
            NahjPage {
                NahjHeading(eyebrow: say("النشاط", "SECTOR"),
                            title: native.demo ? say("نهج ليس نظام مدارس.", "NAHJ is not a school system.") : say("نشاط مؤسستك.", "Your sector."),
                            hint: say("القلب عامّ: يتعلّم كيف تعمل المؤسسة أياً كان نشاطها. والحزمة هنا عقلٌ تشغيلي كامل لقطاع — مهاراته وسياساته وأنظمته ومن يحادثه.",
                                      "The core is sector-agnostic. A pack is a full operating brain for an industry, not a theme."))
                if native.demo {
                    NahjBanner(message: say("أنت في صندوق معزول — بدّل النشاط كما تشاء. لا شيء من هذا يمسّ بيانات مؤسسة حقيقية.", "You are in an isolated sandbox — switch freely."),
                               tone: KitTheme.success, symbol: "checkmark.shield.fill")
                }
                if !channel.isNull { channelCard(channel) }
                VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                    NahjSectionTitle(title: say("الأنشطة الجاهزة", "Available sectors"), meta: "\(list.count)", symbol: "square.stack.3d.up")
                    ForEach(list, id: \.self) { s in sectorCard(s, current: s["code"].string == current) }
                    if !canApply {
                        Text(say("تركيب الحزم متاح للمشرف فأعلى.", "Applying a pack is available to admins and above.")).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                    }
                }
            }
        }
    }

    private func channelCard(_ c: NJSON) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("من يحادث مؤسستك الآن", "Who talks to your organization"), symbol: "bubble.left.and.bubble.right")
            if let who = c["counterpart"].string { Text(NLabels.dataText(who, arabic: ar)).font(.subheadline.weight(.bold)) }
            if let welcome = c["welcome"].string {
                Text(NLabels.dataText(welcome, arabic: ar)).font(.subheadline).foregroundStyle(KitTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .background(KitTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
            }
            let prompts = c["samplePrompts"].array.compactMap(\.string)
            if !prompts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(prompts, id: \.self) { p in
                        Text(NLabels.dataText(p, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().strokeBorder(KitTheme.separator, lineWidth: 1))
                    }
                }
            }
        }
        .kitCard()
    }

    private func symbol(_ code: String?) -> String {
        switch code ?? "" {
        case "education": return "graduationcap.fill"
        case "clinic": return "cross.case.fill"
        case "law": return "building.columns.fill"
        case "logistics": return "shippingbox.fill"
        case "realestate": return "house.fill"
        case "retail": return "cart.fill"
        default: return "building.2.fill"
        }
    }

    private func sectorCard(_ s: NJSON, current: Bool) -> some View {
        let code = s["code"].string
        let name = NLabels.dataText(ar ? (s["nameAr"].string ?? "") : (s["nameEn"].string ?? s["nameAr"].string ?? ""), arabic: ar)
        let seeded = s["isSeeded"].bool == true
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol(code)).font(.title3).foregroundStyle(current ? KitTheme.success : KitTheme.accent)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill((current ? KitTheme.success : KitTheme.accent).opacity(0.14)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.subheadline.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                    if native.demo, let org = s["organizationName"].string {
                        Text(NWords.sectorOrganization(code: code, arabicText: org, arabic: ar)).font(.caption).foregroundStyle(KitTheme.textSecondary)
                    }
                }
                Spacer(minLength: 4)
                if current { NahjPill(text: say("الحالي", "Current"), tint: KitTheme.success) }
            }
            Text(NLabels.dataText(NWords.sectorDescription(code: code, arabicText: s["descriptionAr"].string, arabic: ar), arabic: ar))
                .font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                count("brain", s["skills"].int, say("مهارة", "skills"))
                count("checkmark.shield", s["policies"].int, say("سياسة", "policies"))
                count("powerplug", s["connectors"].int, say("موصل", "connectors"))
            }
            if !current && canApply && (!seeded || !native.demo) {
                // Destructive (it erases skills, policies and cases): the page asks for the explicit confirmation.
                NahjSecondaryButton(title: say("ركّب هذه الحزمة في الويب", "Apply this pack on the web"), symbol: "safari") {
                    KitHaptics.select(); actions.showPage()
                }
            }
            if seeded && !current && native.demo {
                Text(say("الحزمة المبذورة في النشر — لإعادتها أعد التهيئة.", "The seeded pack — re-initialize the deployment to restore it."))
                    .font(.caption).foregroundStyle(KitTheme.textSecondary)
            }
        }
        .padding(KitTheme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KitTheme.surfaceRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous).strokeBorder(current ? KitTheme.success.opacity(0.6) : Color.clear, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
    }

    private func count(_ symbol: String, _ n: Int?, _ label: String) -> some View {
        VStack(spacing: 2) {
            Label("\(n ?? 0)", systemImage: symbol).font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(KitTheme.textPrimary)
            Text(label).font(.caption2).foregroundStyle(KitTheme.textSecondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6)
        .background(KitTheme.surface, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
