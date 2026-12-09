import SwiftUI
import Combine

// MARK: - العمل (GET /api/work, GET /api/approvals; POST /api/work/:id/takeover | resume-ai)

@MainActor
final class NahjWorkModel: ObservableObject {
    struct Bundle: Codable, Equatable {
        var work: [NWorkItem]
        var approvals: [NApproval]
    }
    let resource = KitResource<Bundle>()
    @Published var failure: String?
    @Published var busy: Set<String> = []
    private var native: NahjNative { NahjNative.shared }
    private static let key = "work"
    private var forward: AnyCancellable?

    /// The reading is an object of its own: a pushed case (built from it) redraws when it changes, not only when this model does.
    init() { forward = resource.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() } }

    func load(force: Bool = false) async {
        guard native.isSignedIn else { return }
        await resource.load(key: Self.key, store: native.store, force: force) { [native] in
            async let work: NWorkList = native.api.get("/api/work")
            async let approvals: NApprovalList = NahjTodayModel.soft(NApprovalList(approvalRequests: [])) { try await native.api.get("/api/approvals") }
            return try await Bundle(work: work.workItems, approvals: approvals.approvalRequests)
        }
    }

    /// POST /api/work/:id/takeover (AI -> a person) or /resume-ai (a person -> AI). The server answers the changed item.
    func switchMode(_ item: NWorkItem) async {
        guard !busy.contains(item.id) else { return }
        failure = nil
        busy.insert(item.id)
        defer { busy.remove(item.id) }
        let path = "/api/work/" + NahjPath.segment(item.id) + (item.isAI ? "/takeover" : "/resume-ai")
        do {
            let answer: NWorkItemAnswer = try await native.api.send("POST", path, json: [:])
            if var b = resource.value {
                if let changed = answer.item, let i = b.work.firstIndex(where: { $0.id == item.id }) { b.work[i] = changed }
                else if let i = b.work.firstIndex(where: { $0.id == item.id }) { b.work[i].assignedMode = item.isAI ? "human_takeover" : "ai" }
                resource.replace(b)
                native.store.save(b, key: Self.key)
            }
            KitHaptics.success()
            native.dataChanged()
        } catch let error as KitError {
            failure = NahjCopy.message(error, arabic: native.arabic)
            KitHaptics.error()
        } catch { failure = KitError.server(0, nil).message }
    }
}

struct NahjWorkScreen: View {
    @ObservedObject private var native = NahjNative.shared
    @EnvironmentObject private var actions: NahjHostActions
    @StateObject private var model = NahjWorkModel()
    @State private var filter: NWorkFilter = .all
    @State private var layout: NWorkLayout = .river   // the page opens on the river too
    @State private var shown = NWork.pageSize
    @State private var selectedID: String?
    @Environment(\.scenePhase) private var scenePhase

    private var ar: Bool { native.arabic }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NahjStack {
            Group {
                if !native.settled { KitSkeletonList(rows: 4) }
                else if !native.isSignedIn { NahjSignedOut(arabic: ar) }
                else {
                    KitResourceView(resource: model.resource, retry: { Task { await model.load(force: true) } }) { bundle in
                        GeometryReader { g in
                            if g.size.width >= 640 { twoPanes(bundle) } else { listOnly(bundle) }
                        }
                    }
                }
            }
            .kitBackdrop()
            .navigationTitle(say("العمل", "Work"))
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: NahjWorkRoute.self) { route in
                if let b = model.resource.value, let item = b.work.first(where: { $0.id == route.id }) {
                    detail(item, approvals: b.approvals).navigationTitle(item.code).navigationBarTitleDisplayMode(.inline)
                } else {
                    KitEmptyView(symbol: "tray", title: say("لم تعد هذه الحالة موجودة", "This case is no longer there"))
                }
            }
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
        .onChange(of: filter) { _ in shown = NWork.pageSize }
    }

    // MARK: Layouts

    /// Phone: the list, and a pushed detail.
    private func listOnly(_ b: NahjWorkModel.Bundle) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                header(b)
                queue(b, selectable: false)
            }
            .padding(KitTheme.Space.l)
            .nahjReadable(640)
        }
        .refreshable { await model.load(force: true) }
    }

    /// iPad, Mac, Duo open: the queue beside the case in focus, like the page (≥ 640 wide).
    private func twoPanes(_ b: NahjWorkModel.Bundle) -> some View {
        let selected = b.work.first { $0.id == selectedID } ?? b.work.first
        return HStack(alignment: .top, spacing: KitTheme.Space.l) {
            ScrollView {
                VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                    header(b)
                    queue(b, selectable: true)
                }
                .padding(KitTheme.Space.l)
            }
            .frame(maxWidth: 380)
            .refreshable { await model.load(force: true) }
            ScrollView {
                if let selected {
                    detail(selected, approvals: b.approvals).padding(KitTheme.Space.l)
                } else {
                    KitEmptyView(symbol: "tray", title: say("لا حالات بعد", "No cases yet"))
                }
            }
        }
    }

    // MARK: Pieces

    private func header(_ b: NahjWorkModel.Bundle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(say("العمل / مباشر", "WORK / LIVE")).font(.caption.weight(.heavy)).foregroundStyle(KitTheme.accent)
            Text(say("العمل يتحرك أمامك.", "Watch the work move.")).font(.system(.title, design: .rounded).weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(say("كل حالة لها مسار، قرار، مصدر، وإنسان يستطيع الاستلام فورًا.", "Every case has a path, evidence, and a human takeover switch."))
                .font(.subheadline).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func queue(_ b: NahjWorkModel.Bundle, selectable: Bool) -> some View {
        let counts = NWork.counts(b.work)
        let filtered = NWork.filter(b.work, filter)
        return VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            NahjSectionTitle(title: say("الجاري", "Live"),
                             meta: ar ? "\(NWork.notCompleted(b.work)) لم تكتمل بعد" : "\(NWork.notCompleted(b.work)) not completed")
            if !b.work.isEmpty {
                layoutPicker
                if layout == .river {
                    river(b.work, selectable: selectable)
                } else {
                    funnel(b.work)
                    filters(counts)
                }
            }
            if b.work.isEmpty {
                KitEmptyView(symbol: "tray", title: say("لا حالات عمل بعد", "No cases yet"),
                             message: say("تبدأ حين تُفعَّل أول مهارة أو تصل أول محادثة.", "They start when the first skill is activated or the first conversation arrives."))
                    .frame(minHeight: 220)
            } else if layout == .list, filtered.isEmpty {
                Text(say("لا حالات في هذا التصنيف.", "No cases in this group.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            }
            LazyVStack(spacing: 8) {
                ForEach(layout == .list ? Array(filtered.prefix(shown)) : []) { w in
                    Group {
                        if selectable {
                            Button { KitHaptics.select(); selectedID = w.id } label: { card(w, selected: (selectedID ?? b.work.first?.id) == w.id) }
                                .buttonStyle(KitPress())
                        } else {
                            NavigationLink(value: NahjWorkRoute(id: w.id)) { card(w, selected: false) }
                                .buttonStyle(KitPress())
                                .simultaneousGesture(TapGesture().onEnded { KitHaptics.select() })
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(w.code), \(NLabels.dataText(w.displayName, arabic: ar)), \(NLabels.workState(w.state, arabic: ar)), \(NLabels.risk(w.riskLevel, arabic: ar))")
                    .accessibilityAddTraits(.isButton)
                }
            }
            if layout == .list, filtered.count > shown {
                let next = min(NWork.pageSize, filtered.count - shown)
                NahjSecondaryButton(title: ar ? "عرض المزيد (\(next) من \(filtered.count - shown) متبقية)" : "Show more (\(next) of \(filtered.count - shown) left)") { shown += NWork.pageSize }
            }
        }
        .kitCard()
    }

    private var layoutPicker: some View {
        Picker(say("طريقة العرض", "View"), selection: Binding(get: { layout }, set: { v in KitHaptics.select(); withAnimation(KitMotion.quick) { layout = v } })) {
            ForEach(NWorkLayout.allCases) { Text($0.title(arabic: ar)).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    /// The page's river: a channel per stage with a boat per case; a case a person took over rests on «your bank».
    /// Nothing is written here: a boat only opens its case.
    private func river(_ items: [NWorkItem], selectable: Bool) -> some View {
        let r = NWork.river(items, perChannel: selectable ? 14 : 6)
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(r.channels, id: \.state) { c in
                channel(title: NLabels.workState(c.state, arabic: ar), total: c.total, boats: c.boats, hidden: c.hidden,
                        gate: c.state == "waiting_approval", selectable: selectable)
            }
            channel(title: say("ضفّتك — استلمها موظف", "Your bank — taken over"), total: r.bankTotal, boats: r.bank, hidden: r.bankHidden,
                    gate: false, selectable: selectable, emptyText: say("لا حالة مستلمة الآن", "Nothing taken over"))
        }
    }

    private func channel(title: String, total: Int, boats: [NWorkItem], hidden: Int, gate: Bool, selectable: Bool, emptyText: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(gate && total > 0 ? KitTheme.warning : KitTheme.textSecondary)
                Spacer(minLength: 6)
                Text(verbatim: String(total)).font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(KitTheme.textPrimary)
            }
            if boats.isEmpty {
                if let emptyText, total == 0 { Text(emptyText).font(.footnote).foregroundStyle(KitTheme.textSecondary) }
            } else {
                FlowChips {
                    ForEach(boats) { w in boat(w, selectable: selectable) }
                    if hidden > 0 { Text(verbatim: "+\(hidden)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(KitTheme.textSecondary).padding(.horizontal, 6) }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KitTheme.surfaceRaised.opacity(0.55), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous).strokeBorder(gate && total > 0 ? KitTheme.warning : .clear, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ar ? "\(title): \(total)" : "\(title): \(total)")
    }

    @ViewBuilder
    private func boat(_ w: NWorkItem, selectable: Bool) -> some View {
        let label = "\(w.code), \(NLabels.dataText(w.displayName, arabic: ar)), \(NLabels.workState(w.state, arabic: ar))"
        let face = HStack(spacing: 5) {
            Image(systemName: w.isAI ? "sparkle" : "person.fill").font(.caption2)
            Text(w.code).font(.caption.weight(.bold).monospaced())
        }
        .foregroundStyle(KitTheme.textPrimary)
        .padding(.horizontal, 10).frame(minHeight: 44)
        .background(Capsule().fill(KitTheme.surface))
        .overlay(Capsule().strokeBorder(NLabels.riskTint(w.riskLevel), lineWidth: 1.5))
        if selectable {
            Button { KitHaptics.select(); selectedID = w.id } label: { face }
                .buttonStyle(KitPress()).accessibilityLabel(label)
        } else {
            NavigationLink(value: NahjWorkRoute(id: w.id)) { face }
                .buttonStyle(KitPress())
                .simultaneousGesture(TapGesture().onEnded { KitHaptics.select() })
                .accessibilityLabel(label)
        }
    }

    /// How many cases sit at each stage (the page's funnel): drawn from the cases themselves.
    private func funnel(_ items: [NWorkItem]) -> some View {
        let stages = NWork.funnel(items)
        let maxN = max(1, stages.map(\.count).max() ?? 1)
        return VStack(spacing: 6) {
            ForEach(stages, id: \.state) { s in
                HStack(spacing: 8) {
                    Text(NLabels.workState(s.state, arabic: ar)).font(.caption).foregroundStyle(KitTheme.textSecondary)
                        .frame(width: 118, alignment: .leading).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    GeometryReader { g in
                        Capsule().fill(KitTheme.separator.opacity(0.5))
                            .overlay(alignment: .leading) {
                                Capsule().fill(s.state == "escalated" ? KitTheme.warning : KitTheme.accent)
                                    .frame(width: s.count == 0 ? 0 : max(6, g.size.width * CGFloat(s.count) / CGFloat(maxN)))
                            }
                    }
                    .frame(height: 6)
                    Text("\(s.count)").font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary).frame(minWidth: 22, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func filters(_ counts: [NWorkFilter: Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(NWorkFilter.allCases) { f in
                    Button { KitHaptics.select(); withAnimation(KitMotion.quick) { filter = f } } label: {
                        HStack(spacing: 6) {
                            Text(f.title(arabic: ar))
                            Text("\(counts[f] ?? 0)").font(.caption.monospacedDigit()).opacity(0.8)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .foregroundStyle(filter == f ? Color.white : KitTheme.textPrimary)
                        .background(Capsule().fill(filter == f ? KitTheme.brand : KitTheme.surfaceRaised))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == f ? [.isSelected, .isButton] : .isButton)
                }
            }
        }
    }

    private func card(_ w: NWorkItem, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(NLabels.riskTint(w.riskLevel)).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(w.code).font(.caption.weight(.bold).monospaced()).foregroundStyle(KitTheme.textSecondary)
                Spacer(minLength: 4)
                Image(systemName: w.isAI ? "sparkle" : "person.fill").font(.caption).foregroundStyle(KitTheme.textSecondary).accessibilityHidden(true)
            }
            Text(NLabels.dataText(w.displayName, arabic: ar)).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary).multilineTextAlignment(.leading)
            if !w.currentStepTitle.isEmpty {
                Text(NLabels.dataText(w.currentStepTitle, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.leading).lineLimit(2)
            }
            NahjStepper(steps: NWork.steps(w.state, arabic: ar), compact: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? KitTheme.accentSoft : KitTheme.surfaceRaised.opacity(0.55), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous).strokeBorder(selected ? KitTheme.accent : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
    }

    // MARK: The case in focus

    private func detail(_ w: NWorkItem, approvals: [NApproval]) -> some View {
        let approvalID = NApprovals.byWork(approvals)[w.id]
        return ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(w.code).font(.caption.weight(.bold).monospaced()).foregroundStyle(KitTheme.textSecondary)
                            Text(NLabels.dataText(w.displayName, arabic: ar)).font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                            if !w.skillName.isEmpty { Text(NLabels.dataText(w.skillName, arabic: ar)).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                        }
                        Spacer(minLength: 8)
                        VStack(spacing: 2) {
                            Image(systemName: w.isAI ? "sparkle" : "person.fill").font(.title3).foregroundStyle(w.isAI ? KitTheme.accent : KitTheme.info)
                            Text(w.isAI ? say("نهج", "NAHJ") : say("موظف", "Staff")).font(.caption2.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    FlowChips {
                        KitChip(text: NLabels.workState(w.state, arabic: ar), tint: KitTheme.info)
                        KitChip(text: NLabels.risk(w.riskLevel, arabic: ar), tint: NLabels.riskTint(w.riskLevel))
                    }
                    NahjStepper(steps: NWork.steps(w.state, arabic: ar))
                    // The page shows the progress beside the stages (WorkView: item.progressPercent).
                    Text("\(w.progressPercent)%").font(KitTheme.number(.title3)).foregroundStyle(KitTheme.textPrimary)
                        .accessibilityLabel(ar ? "التقدّم \(w.progressPercent)%" : "Progress \(w.progressPercent)%")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .kitCard()

                if !w.currentStepTitle.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(KitTheme.accent).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(say("الآن", "NOW")).font(.caption2.weight(.heavy)).foregroundStyle(KitTheme.textSecondary)
                            Text(NLabels.dataText(w.currentStepTitle, arabic: ar)).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .kitCard()
                    .accessibilityElement(children: .combine)
                }

                if !w.timeline.isEmpty {
                    VStack(alignment: .leading, spacing: KitTheme.Space.m) {
                        NahjSectionTitle(title: say("سجل الحالة", "Case timeline"), symbol: "clock.arrow.circlepath")
                        ForEach(Array(w.timeline.prefix(5).enumerated()), id: \.offset) { _, t in timelineRow(t) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .kitCard()
                }

                if let failure = model.failure { NahjBanner(message: failure) }

                VStack(spacing: 10) {
                    if let approvalID {
                        NahjPrimaryButton(title: say("قرار مطلوب", "Decision required"), symbol: "checkmark.shield", tone: KitTheme.danger) { actions.openApproval(approvalID) }
                    }
                    if w.isAI {
                        NahjSecondaryButton(title: say("استلم", "Take over"), symbol: "hand.raised", busy: model.busy.contains(w.id)) { Task { await model.switchMode(w) } }
                    } else {
                        NahjSecondaryButton(title: say("أعد نهج", "Resume AI"), symbol: "play.fill", busy: model.busy.contains(w.id)) { Task { await model.switchMode(w) } }
                    }
                }
            }
            .padding(KitTheme.Space.l)
            .nahjReadable(680)
        }
        .kitBackdrop()
    }

    private func timelineRow(_ t: NTimelineEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: t.actor == "ai" ? "sparkle" : t.actor == "human" ? "person.fill" : "gearshape")
                .font(.footnote).foregroundStyle(t.actor == "ai" ? KitTheme.accent : t.actor == "human" ? KitTheme.info : KitTheme.textSecondary)
                .frame(width: 22, height: 22).background(Circle().fill(KitTheme.surfaceRaised)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(NLabels.dataText(t.title, arabic: ar)).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                if let b = t.badge, !b.isEmpty { KitChip(text: NLabels.badge(b, arabic: ar), tint: KitTheme.textSecondary) }
                if let d = t.details, !d.isEmpty { Text(NLabels.dataText(d, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true) }
                Text(t.time).font(.caption2).foregroundStyle(KitTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
