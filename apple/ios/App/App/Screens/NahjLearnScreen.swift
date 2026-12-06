import SwiftUI

// MARK: - يتعلّم (GET /api/learn; POST /api/learn/clarify)

@MainActor
final class NahjLearnModel: ObservableObject {
    let resource = KitResource<NLearnList>()
    @Published var failure: String?
    @Published var busy: Set<String> = []
    private var native: NahjNative { NahjNative.shared }
    private static let key = "learn"

    func load(force: Bool = false) async {
        guard native.isSignedIn else { return }
        await resource.load(key: Self.key, store: native.store, force: force) { [native] in
            try await native.api.get("/api/learn")
        }
    }

    /// POST /api/learn/clarify: the proposal is settled when all its questions are answered; the server answers the proposal.
    func answer(_ p: NProposal, question q: NClarification, option: String) async {
        guard !busy.contains(p.id) else { return }
        failure = nil
        busy.insert(p.id)
        defer { busy.remove(p.id) }
        do {
            let answer: NProposalAnswer = try await native.api.send("POST", "/api/learn/clarify",
                                                                    json: NLearn.answerBody(proposalId: p.id, clarificationId: q.id, answer: option))
            if var list = resource.value, let i = list.proposals.firstIndex(where: { $0.id == p.id }) {
                if let changed = answer.proposal { list.proposals[i] = changed }
                else {
                    // The page's own fallback: settled, with the answer recorded.
                    list.proposals[i].status = "resolved"
                    if let j = list.proposals[i].clarifications.firstIndex(where: { $0.id == q.id }) { list.proposals[i].clarifications[j].selectedAnswer = option }
                }
                resource.replace(list)
                native.store.save(list, key: Self.key)
            }
            KitHaptics.success()
            native.dataChanged()
        } catch let error as KitError {
            failure = NahjCopy.message(error, arabic: native.arabic)
            KitHaptics.error()
            if case .conflict = error { await load(force: true); native.dataChanged() }
        } catch { failure = KitError.server(0, nil).message }
    }
}

struct NahjLearnScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @EnvironmentObject private var actions: NahjHostActions
    @StateObject private var model = NahjLearnModel()
    @Environment(\.scenePhase) private var scenePhase

    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjStack {
            Group {
                if !native.settled { KitSkeletonList(rows: 4) }
                else if !native.isSignedIn { NahjSignedOut(arabic: ar) }
                else {
                    KitResourceView(resource: model.resource, retry: { Task { await model.load(force: true) } }) { list in
                        content(list.proposals)
                    }
                }
            }
            .kitBackdrop()
            .navigationTitle(say("يتعلّم", "Learn"))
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

    private func content(_ proposals: [NProposal]) -> some View {
        let stats = NLearn.stats(proposals)
        let open = proposals.filter(\.isPending)
        return GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                    header
                    if g.size.width >= 760 {
                        HStack(alignment: .top, spacing: KitTheme.Space.l) {
                            radar(stats, total: proposals.count).frame(width: 300)
                            feed(open)
                        }
                    } else {
                        radar(stats, total: proposals.count)
                        feed(open)
                    }
                }
                .padding(KitTheme.Space.l)
                .nahjReadable(1000)
            }
            .refreshable { await model.load(force: true) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(say("التعلّم / الإشارات", "LEARN / SIGNALS")).font(.caption.weight(.heavy)).foregroundStyle(KitTheme.accent)
            Text(say("نهج لاحظ شيئًا.", "NAHJ noticed something.")).font(.system(.title, design: .rounded).weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(say("المشاهدة ليست حقيقة. أنت من يحوّلها إلى معرفة معتمدة.", "Observation becomes truth only after review."))
                .font(.subheadline).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Every number comes from the signals listed here: what the reader sees in the list is what the tiles count.
    private func radar(_ s: NLearnStats, total: Int) -> some View {
        VStack(spacing: KitTheme.Space.m) {
            ZStack {
                Circle().stroke(KitTheme.separator.opacity(0.6), lineWidth: 12)
                Circle().trim(from: 0, to: CGFloat(s.resolvedShare) / 100)
                    .stroke(KitTheme.accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(total == 0 ? "—" : "\(s.resolvedShare)%").font(KitTheme.number(.title)).foregroundStyle(KitTheme.textPrimary)
                    Text(say("من الإشارات محسوم", "signals resolved")).font(.caption2).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
                }
                .padding(18)
            }
            .frame(width: 140, height: 140)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(total == 0 ? say("لا إشارات بعد", "No signals yet") : (ar ? "\(s.resolvedShare)% من الإشارات محسوم" : "\(s.resolvedShare)% of signals resolved"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                mini("\(s.open)", say("بانتظارك", "OPEN"))
                mini("\(s.observedCases)", say("حالة مرصودة", "OBSERVED"))
                mini("\(s.conflicts)", say("تعارض", "CONFLICT"))
                mini("\(s.improvements)", say("تحسين", "BETTER"))
            }
        }
        .frame(maxWidth: .infinity)
        .kitCard()
    }

    private func mini(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(KitTheme.number(.title3)).foregroundStyle(KitTheme.textPrimary)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(KitTheme.surfaceRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func feed(_ open: [NProposal]) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("إشارات اليوم", "Signals"), meta: "\(open.count)")
            if let failure = model.failure { NahjBanner(message: failure) }
            if open.isEmpty {
                KitEmptyView(symbol: "dot.radiowaves.left.and.right", title: say("لا إشارات بانتظارك", "No signals waiting"),
                             message: say("حين يلاحظ نهج نمطاً أو تعارضاً جديداً يظهر هنا.", "When NAHJ notices a new pattern or conflict it appears here."))
                    .frame(minHeight: 220)
            }
            ForEach(open) { p in signal(p) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tone(_ type: String) -> (symbol: String, tint: Color) {
        switch type {
        case "new_skill": return ("sparkles", KitTheme.success)
        case "conflict": return ("exclamationmark.triangle.fill", KitTheme.warning)
        case "process_drift": return ("arrow.triangle.branch", KitTheme.danger)
        case "improvement": return ("lightbulb.fill", KitTheme.info)
        case "single_person_risk": return ("person.fill.questionmark", KitTheme.info)
        case "outdated_source": return ("doc.badge.clock", KitTheme.warning)
        default: return ("sparkles", KitTheme.accent)
        }
    }

    private func signal(_ p: NProposal) -> some View {
        let t = tone(p.type)
        let q = NLearn.question(of: p)
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: t.symbol).foregroundStyle(t.tint).frame(width: 30, height: 30)
                    .background(t.tint.opacity(0.14), in: Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(NLearn.kindLabel(p.type, arabic: ar)).font(.caption2.weight(.heavy)).foregroundStyle(t.tint)
                    Text(NLabels.dataText(ar ? p.title : (p.titleEn ?? p.title), arabic: ar)).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Text("\(p.observedCasesCount)").font(KitTheme.number(.title3)).foregroundStyle(KitTheme.textPrimary)
                    .accessibilityLabel(ar ? "\(p.observedCasesCount) حالة" : "\(p.observedCasesCount) cases")
            }
            if let a = p.methodA, let b = p.methodB { evidence(a, b) }
            if let q {
                VStack(alignment: .leading, spacing: 8) {
                    Text(NLabels.dataText(q.question, arabic: ar)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    ForEach(q.options, id: \.self) { option in
                        Button { Task { await model.answer(p, question: q, option: option) } } label: {
                            HStack {
                                Text(NLabels.dataText(option, arabic: ar)).multilineTextAlignment(.leading)
                                Spacer(minLength: 6)
                                if model.busy.contains(p.id) { ProgressView() }
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).frame(minHeight: 48)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(KitTheme.textPrimary)
                            .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 1))
                        }
                        .buttonStyle(KitPress())
                        .disabled(model.busy.contains(p.id))
                    }
                }
                .padding(12)
                .background(KitTheme.accentSoft, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
            } else if let d = p.details, !d.isEmpty {
                Text(NLabels.dataText(d, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(KitTheme.surfaceRaised.opacity(0.6), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .accessibilityElement(children: .contain)
    }

    /// The two ways of doing the same job, side by side, with how often each is used.
    private func evidence(_ a: NMethod, _ b: NMethod) -> some View {
        let total = max(1, a.percentage + b.percentage)
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    Capsule().fill(KitTheme.accent).frame(width: max(4, g.size.width * CGFloat(a.percentage / total)))
                    Capsule().fill(KitTheme.info).frame(width: max(4, g.size.width * CGFloat(b.percentage / total)))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            HStack(alignment: .top, spacing: 12) {
                legend(a, KitTheme.accent)
                legend(b, KitTheme.info)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(NLabels.dataText(a.name, arabic: ar)) \(Int(a.percentage.rounded()))%, \(NLabels.dataText(b.name, arabic: ar)) \(Int(b.percentage.rounded()))%")
    }

    private func legend(_ m: NMethod, _ tint: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8).padding(.top, 4)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(Int(m.percentage.rounded()))%").font(.footnote.weight(.bold).monospacedDigit())
                Text(NLabels.dataText(m.name, arabic: ar)).font(.caption).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
