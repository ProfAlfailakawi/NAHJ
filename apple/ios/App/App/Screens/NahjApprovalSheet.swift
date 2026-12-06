import SwiftUI
import Combine

// MARK: - بوابة الاعتماد — a decision record, not an «OK» button
//
// What the approver sees before pressing: which version of the skill will execute, the evidence the request rests on,
// the rule that stopped the execution and what will be written to the system. The reason is mandatory when the risk
// is high or critical, and it is stored with the decision in the audit trail. Same endpoints as the page's dialog:
// GET /api/approvals, GET /api/approvals/:id/record, POST /api/approvals/:id/decide, POST /api/work/:id/takeover.

@MainActor
final class NahjApprovalModel: ObservableObject {
    let approvals = KitResource<NApprovalList>()
    let record = KitResource<NRecordAnswer>()
    @Published var busy = false
    @Published var failure: String?
    @Published var finished = false
    private var native: NahjNative { NahjNative.shared }
    private var forward: [AnyCancellable] = []

    /// The two readings are objects of their own: the sheet redraws when either of them changes, not only when this model does.
    init() {
        forward = [approvals.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
                   record.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }]
    }

    func load(id: String, force: Bool = false) async {
        guard native.isSignedIn else { return }
        async let list: Void = approvals.load(key: "approvals", store: native.store, force: true) { [native] in
            try await native.api.get("/api/approvals")
        }
        async let rec: Void = record.load(key: "record:" + id, store: native.store, force: force) { [native] in
            try await native.api.get("/api/approvals/" + NahjPath.segment(id) + "/record")
        }
        _ = await (list, rec)
    }

    /// POST /api/approvals/:id/decide. The server is the judge: role, «already decided», mandatory reason.
    func decide(_ approval: NApproval, approved: Bool, reason: String) async {
        guard !busy else { return }
        failure = nil
        busy = true
        defer { busy = false }
        do {
            let answer: NDecideAnswer = try await native.api.send("POST", "/api/approvals/" + NahjPath.segment(approval.id) + "/decide",
                                                                   json: NApprovals.decisionBody(approved: approved, reason: reason))
            if answer.success == false { failure = answer.message ?? NahjCopy.notApplied(arabic: native.arabic); KitHaptics.error(); return }
            KitHaptics.success()
            finished = true
            native.dataChanged()
        } catch let error as KitError {
            failure = NahjCopy.message(error, arabic: native.arabic)
            KitHaptics.error()
            // A decision that was already taken (409): the lists are stale, read them again.
            if case .conflict = error { native.dataChanged() }
        } catch { failure = KitError.server(0, nil).message }
    }

    /// POST /api/work/:id/takeover: the case goes to a person; the decision stays pending.
    func takeOver(_ approval: NApproval) async {
        guard !busy else { return }
        failure = nil
        busy = true
        defer { busy = false }
        do {
            let _: NWorkItemAnswer = try await native.api.send("POST", "/api/work/" + NahjPath.segment(approval.workItemId) + "/takeover", json: [:])
            KitHaptics.success()
            finished = true
            native.dataChanged()
        } catch let error as KitError {
            failure = NahjCopy.message(error, arabic: native.arabic)
            KitHaptics.error()
        } catch { failure = KitError.server(0, nil).message }
    }
}

struct NDecideAnswer: Decodable { var success: Bool?; var message: String? }

struct NahjApprovalSheet: View {
    let approvalID: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var native = NahjNative.shared
    @StateObject private var model = NahjApprovalModel()
    @State private var reason = ""
    @FocusState private var reasonFocused: Bool

    private var ar: Bool { native.arabic }
    private var approval: NApproval? { model.approvals.value?.approvalRequests.first { $0.id == approvalID } }
    private func say(_ a: String, _ e: String) -> String { NLang.pick(a, e, arabic: ar) }

    var body: some View {
        NavigationStack {
            Group {
                switch model.approvals.state {
                case .idle, .loading: KitSkeletonList(rows: 4)
                case .failed(let error): KitErrorView(error: error) { Task { await model.load(id: approvalID, force: true) } }
                case .loaded:
                    if let approval, approval.isPending { form(approval) }
                    else {
                        KitEmptyView(symbol: "checkmark.seal", title: say("حُسم هذا الطلب", "This request is settled"),
                                     message: say("لم يعد معلّقاً: قرّره شخص آخر، أو انتهى.", "It is no longer pending: someone else decided it, or it ended."),
                                     actionTitle: say("إغلاق", "Close")) { dismiss() }
                    }
                }
            }
            .kitBackdrop()
            .navigationTitle(say("قرارك مطلوب", "Your decision is required"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(say("إغلاق", "Close")) { dismiss() }.disabled(model.busy)
                }
            }
        }
        .task(id: approvalID) { await model.load(id: approvalID) }
        .onChange(of: model.finished) { done in if done { dismiss() } }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(model.busy)
    }

    private func form(_ a: NApproval) -> some View {
        let rec = model.record.value?.record
        let required = NApprovals.reasonRequired(approval: a, record: rec)
        let missing = NApprovals.reasonMissing(required: required, reason: reason)
        return ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                header(a)
                recordView(rec)
                reasonField(a, required: required)
                if let failure = model.failure { NahjBanner(message: failure) }
                actions(a, missing: missing)
            }
            .padding(KitTheme.Space.l)
            .nahjReadable(680)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func header(_ a: NApproval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NLabels.dataText(a.workTitle, arabic: ar)).font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(NLabels.dataText(a.reasonDescription, arabic: ar)).font(.subheadline).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            FlowChips {
                KitChip(text: NLabels.reason(a.reasonCode, arabic: ar), tint: KitTheme.info)
                KitChip(text: NLabels.risk(a.riskLevel, arabic: ar), tint: NLabels.riskTint(a.riskLevel))
                if !a.requiredRole.isEmpty {
                    KitChip(text: ar ? "يعتمده: \(NLabels.role(a.requiredRole, arabic: true))" : "Approver: \(a.requiredRole)", tint: KitTheme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func recordView(_ rec: NDecisionRecord?) -> some View {
        switch model.record.state {
        case .idle, .loading:
            HStack(spacing: 8) { ProgressView(); Text(say("يُحمَّل سجل القرار…", "Loading decision record…")).font(.footnote).foregroundStyle(KitTheme.textSecondary) }
                .accessibilityElement(children: .combine)
        case .failed:
            // The record is an addition: not having it never blocks the decision (the server enforces the reason anyway).
            NahjBanner(message: say("تعذّر تحميل سجل القرار. يمكنك القرار مع ذلك.", "The decision record could not load. You can still decide."), tone: KitTheme.warning, symbol: "info.circle.fill")
        case .loaded:
            if let rec {
                VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                    recordSection(say("المهارة التي ستنفّذ", "Skill that will execute")) {
                        if let s = rec.skill {
                            Text(NLabels.dataText(s.name, arabic: ar)).font(.body.weight(.semibold)) +
                            Text(" · " + say("الإصدار", "version") + " v\(s.version ?? 1)" + ((s.changeSummary ?? "").isEmpty ? "" : " — " + NLabels.dataText(s.changeSummary, arabic: ar)))
                                .font(.subheadline).foregroundColor(KitTheme.textSecondary)
                        } else {
                            Text(say("الطلب غير مرتبط بمهارة مسجّلة.", "Not linked to a recorded skill.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
                        }
                    }
                    if let p = rec.policy {
                        recordSection(say("القاعدة التي أوقفت التنفيذ", "Policy rule that fired")) {
                            Text(NLabels.reason(p.code, arabic: ar)).font(.body.weight(.semibold))
                            Text(p.code).font(.caption.monospaced()).foregroundStyle(KitTheme.textSecondary).textSelection(.enabled)
                            if let prov = p.provenance, !prov.isEmpty {
                                Text(NLabels.provenance(prov, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                            }
                        }
                    }
                    if !rec.evidence.isEmpty {
                        recordSection(say("الدليل", "Evidence")) {
                            ForEach(Array(rec.evidence.enumerated()), id: \.offset) { _, e in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.label).font(.caption).foregroundStyle(KitTheme.textSecondary)
                                    Text(e.value).font(.subheadline)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    if !rec.preview.isEmpty {
                        recordSection(say("ما سيُنفَّذ عند الاعتماد", "What executes on approval")) {
                            ForEach(Array(rec.preview.enumerated()), id: \.offset) { _, line in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(NLabels.field(line.field, arabic: ar)).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(plain(line.before)).font(.subheadline).strikethrough().foregroundStyle(KitTheme.textSecondary)
                                        Image(systemName: ar ? "arrow.left" : "arrow.right").font(.caption).foregroundStyle(KitTheme.textSecondary).accessibilityHidden(true)
                                        Text(plain(line.after)).font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.success)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel("\(NLabels.field(line.field, arabic: ar)): \(plain(line.before)) → \(plain(line.after))")
                            }
                        }
                    }
                    if let red = rec.compliance?.redactedFields, !red.isEmpty {
                        NahjBanner(message: ar ? "حُجبت بيانات المريض في المعاينة: " + red.map { NLabels.field($0, arabic: true) }.joined(separator: "، ")
                                               : "Patient data redacted in preview: " + red.joined(separator: ", "),
                                   tone: KitTheme.info, symbol: "lock.shield.fill")
                    }
                }
            } else {
                EmptyView()
            }
        }
    }

    /// A raw state («waiting_approval») reads as its Arabic words; anything else as it came.
    private func plain(_ v: String) -> String { ar ? (NLabels.workStateAR[v] ?? v) : v }

    private func recordSection<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.bold)).foregroundStyle(KitTheme.textSecondary).textCase(nil).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
    }

    private func reasonField(_ a: NApproval, required: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(say("سبب قرارك", "Reason for your decision")).font(.subheadline.weight(.semibold))
                if required { Text("*").foregroundStyle(KitTheme.danger).accessibilityHidden(true) }
                else { Text(say("(اختياري)", "(optional)")).font(.caption).foregroundStyle(KitTheme.textSecondary) }
            }
            TextField(say("مثال: راجعتُ المستندات وطابقت الرسوم مع اللائحة", "e.g. Reviewed documents and matched fees to policy"),
                      text: $reason, axis: .vertical)
                .lineLimit(2...6)
                .focused($reasonFocused)
                .padding(10)
                .background(KitTheme.surface, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 1))
                .onChange(of: reason) { v in if v.count > 1000 { reason = String(v.prefix(1000)) } }
                .accessibilityLabel(say("سبب قرارك", "Reason for your decision"))
            Text(required
                 ? (ar ? "مطلوب لأن الطلب «\(NLabels.risk(a.riskLevel, arabic: true))». يُحفظ مع القرار في سجل التدقيق."
                       : "Required for \(NLabels.risk(a.riskLevel, arabic: false).lowercased()) requests. Stored with the decision in the audit trail.")
                 : say("يُحفظ مع القرار في سجل التدقيق.", "Stored with the decision in the audit trail."))
                .font(.caption).foregroundStyle(KitTheme.textSecondary)
        }
    }

    private func actions(_ a: NApproval, missing: Bool) -> some View {
        VStack(spacing: 10) {
            NahjPrimaryButton(title: say("اعتمد ونفّذ", "Approve & execute"), symbol: "checkmark", busy: model.busy, disabled: missing) {
                reasonFocused = false
                Task { await model.decide(a, approved: true, reason: reason) }
            }
            HStack(spacing: 10) {
                NahjSecondaryButton(title: say("استلم الحالة", "Take over"), symbol: "hand.raised", disabled: model.busy) {
                    Task { await model.takeOver(a) }
                }
                NahjSecondaryButton(title: say("ارفض الطلب", "Reject"), symbol: "xmark", disabled: model.busy || missing, tone: KitTheme.danger) {
                    reasonFocused = false
                    Task { await model.decide(a, approved: false, reason: reason) }
                }
            }
            if missing {
                Text(say("اكتب سبباً (٣ أحرف على الأقل) لتُفعَّل أزرار القرار.", "Write a reason (at least 3 characters) to enable the decision buttons."))
                    .font(.caption).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Shared helpers

/// Chips that wrap onto the next line instead of squeezing (large text, narrow Duo screen).
struct FlowChips<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.layoutDirection) private var direction
    var body: some View {
        FlowLayout(spacing: 6, rtl: direction == .rightToLeft) { content() }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var rtl = false
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, usedW: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing; rowH = max(rowH, size.height); usedW = max(usedW, x - spacing)
        }
        return CGSize(width: proposal.width ?? usedW, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = rtl ? bounds.maxX : bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            let overflow = rtl ? (x - size.width < bounds.minX) : (x + size.width > bounds.maxX)
            if overflow, abs(x - (rtl ? bounds.maxX : bounds.minX)) > 0.5 { x = rtl ? bounds.maxX : bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: rtl ? x - size.width : x, y: y), proposal: ProposedViewSize(size))
            x += rtl ? -(size.width + spacing) : (size.width + spacing)
            rowH = max(rowH, size.height)
        }
    }
}

enum NahjCopy {
    /// The words for a failed request. 402 never names a plan or a price on iOS (App Store 3.1.1).
    @MainActor static func message(_ error: KitError, arabic: Bool) -> String {
        if case .server(402, _) = error { return arabic ? NErrors.paymentRequiredAR : NErrors.paymentRequiredEN }
        return error.message
    }
    static func notApplied(arabic: Bool) -> String {
        NLang.pick("لم يُنفَّذ القرار — تحقّق من صلاحيتك أو أن الطلب لم يُحسم من قبل",
                   "Decision not applied — check your permission or whether it was already decided", arabic: arabic)
    }
}
