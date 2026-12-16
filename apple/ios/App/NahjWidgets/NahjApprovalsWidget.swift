import WidgetKit
import SwiftUI
import AppIntents

// MARK: - «اعتمادات تنتظرك»: the waiting requests, each with an «افتح» button to its approval sheet
//
// Reads only the stored reading the app shares with its widgets (keychain access group, no App Group): per request
// the kind of action, its risk and its age. Never the case title or a contact, and the kinds are redacted while the
// device is locked (StandBy). No button here decides anything: «افتح» opens the request's sheet in the app, the
// arrows (iOS 17+) only flip the widget's own page. A Focus whose filter hides approvals empties it to a quiet card.

enum NahjApprovalsWidgetPage {
    private static let key = "nahj.approvalsWidget.page"
    private static let ownerKey = "nahj.approvalsWidget.owner"

    static func current(owner: String?) -> Int {
        let d = UserDefaults.standard
        guard let owner, d.string(forKey: ownerKey) == owner else { return 0 }
        return d.integer(forKey: key)
    }

    static func set(_ page: Int, owner: String?) {
        let d = UserDefaults.standard
        d.set(page, forKey: key)
        d.set(owner, forKey: ownerKey)
    }

    static func perPage(_ family: WidgetFamily) -> Int { family == .systemLarge ? 5 : 2 }
}

@available(iOS 17.0, *)
struct NahjApprovalsPageIntent: AppIntent {
    static let title: LocalizedStringResource = "تصفّح طلبات الاعتماد"
    static let isDiscoverable = false

    @Parameter(title: "الخطوة", default: 1)
    var step: Int
    @Parameter(title: "في الصفحة", default: 2)
    var perPage: Int

    init() {}
    init(step: Int, perPage: Int) { self.step = step; self.perPage = perPage }

    func perform() async throws -> some IntentResult {
        let b = NahjShared.readBriefing()
        let next = NahjApprovalsPage.step(NahjApprovalsWidgetPage.current(owner: b?.account), by: step,
                                          count: b?.approvals.count ?? 0, perPage: perPage)
        NahjApprovalsWidgetPage.set(next, owner: b?.account)
        return .result()
    }
}

struct NahjApprovalsEntry: TimelineEntry {
    let date: Date
    let briefing: NahjBriefing?
    let focus: NahjFocusState
    let page: Int
}

struct NahjApprovalsProvider: TimelineProvider {
    func placeholder(in context: Context) -> NahjApprovalsEntry {
        NahjApprovalsEntry(date: Date(), briefing: Self.sample, focus: .normal, page: 0)
    }
    func getSnapshot(in context: Context, completion: @escaping (NahjApprovalsEntry) -> Void) {
        let b = NahjShared.readBriefing() ?? (context.isPreview ? Self.sample : nil)
        completion(NahjApprovalsEntry(date: Date(), briefing: b, focus: NahjShared.readFocus(), page: NahjApprovalsWidgetPage.current(owner: b?.account)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NahjApprovalsEntry>) -> Void) {
        let now = Date()
        let b = NahjShared.readBriefing()
        let focus = NahjShared.readFocus()
        let page = NahjApprovalsWidgetPage.current(owner: b?.account)
        // The ages move on by themselves: a fresh entry every quarter hour.
        let entries = (0..<8).map { NahjApprovalsEntry(date: now.addingTimeInterval(Double($0) * 900), briefing: b, focus: focus, page: page) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(2 * 3600))))
    }

    static let sample = NahjBriefing(account: "", role: "", updatedAt: Date(), headline: "", detail: "", primary: 3, primaryLabel: "",
                                     secondary: 0, secondaryLabel: "", destination: "today", arabic: true, approvals: [
                                        NahjApprovalRef(id: "a", kind: "استرداد مبلغ", risk: 2, requestedAt: Date().addingTimeInterval(-7200)),
                                        NahjApprovalRef(id: "b", kind: "إرسال عرض سعر", risk: 1, requestedAt: Date().addingTimeInterval(-1500)),
                                        NahjApprovalRef(id: "c", kind: "تعديل موعد", risk: 0, requestedAt: Date().addingTimeInterval(-300)),
                                     ])
}

struct NahjApprovalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NahjApprovals", provider: NahjApprovalsProvider()) { entry in
            NahjApprovalsView(entry: entry)
        }
        .configurationDisplayName("اعتمادات تنتظرك")
        .description("طلبات الاعتماد التي تنتظرك، وزر «افتح» لكل طلب. القرار من داخل نهج فقط.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .accountCarPlayPolicy()
        .approvalsContentMargins()
    }
}

private extension WidgetConfiguration {
    func approvalsContentMargins() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) { return self.contentMarginsDisabled() } else { return self }
    }
}

struct NahjApprovalsView: View {
    let entry: NahjApprovalsEntry
    @Environment(\.widgetFamily) private var family

    private var arabic: Bool { entry.briefing?.arabic ?? NahjShared.deviceIsArabic }
    private var refs: [NahjApprovalRef] { entry.focus.showApprovals ? (entry.briefing?.approvals ?? []) : [] }
    private var perPage: Int { NahjApprovalsWidgetPage.perPage(family) }
    private var pages: Int { NahjApprovalsPage.pages(count: refs.count, perPage: perPage) }
    private var page: Int { pages == 0 ? 0 : min(entry.page, pages - 1) }

    var body: some View {
        Group {
            if family == .systemSmall { small } else { list }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .approvalsBackground()
        // Small: the card opens the most urgent request's sheet. Larger: each row has its own «افتح»; the rest opens «اليوم».
        .widgetURL(family == .systemSmall ? (refs.first.map { NahjLink.url(NahjApprovalLink.destination($0.id)) } ?? NahjLink.url("today"))
                                          : NahjLink.url("today"))
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(NahjPalette.tint)
            Text(arabic ? "اعتمادات" : "Approvals").font(.caption.weight(.semibold)).foregroundStyle(NahjPalette.tint)
            Spacer(minLength: 0)
            pager
        }
    }

    @ViewBuilder private var pager: some View {
        if pages > 1 {
            if #available(iOS 17.0, *) {
                HStack(spacing: 6) {
                    Button(intent: NahjApprovalsPageIntent(step: -1, perPage: perPage)) { Image(systemName: arabic ? "chevron.right" : "chevron.left") }
                        .accessibilityLabel(arabic ? "السابق" : "Previous")
                    Text(verbatim: "\(page + 1)/\(pages)").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                    Button(intent: NahjApprovalsPageIntent(step: 1, perPage: perPage)) { Image(systemName: arabic ? "chevron.left" : "chevron.right") }
                        .accessibilityLabel(arabic ? "التالي" : "Next")
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.bold))
                .foregroundStyle(NahjPalette.tint)
            }
        }
    }

    private var countLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: String(refs.count)).font(.system(size: family == .systemSmall ? 40 : 30, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
            Text(refs.count == 0 ? NahjApprovalWords.waiting(0, arabic: arabic) : (arabic ? "تنتظر قرارك" : "need your decision"))
                .font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
        }
    }

    private var quiet: some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer(minLength: 0)
            Image(systemName: entry.briefing == nil ? "person.crop.circle" : "moon.fill").font(.title3).foregroundStyle(NahjPalette.tint)
            Text(entry.briefing == nil ? (arabic ? "افتح نهج" : "Open NAHJ")
                 : (arabic ? "مخفية في هذا التركيز" : "Hidden in this Focus"))
                .font(.headline).foregroundStyle(.white)
        }
    }

    private func row(_ ref: NahjApprovalRef) -> some View {
        HStack(spacing: 8) {
            Circle().fill(ref.risk >= 2 ? Color.orange : NahjPalette.tint).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(NahjApprovalWords.kind(ref, arabic: arabic)).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .lineLimit(1).privacySensitive()
                Text([NahjApprovalWords.risk(ref.risk, arabic: arabic), NahjApprovalWords.age(since: ref.requestedAt, now: entry.date, arabic: arabic)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            Spacer(minLength: 4)
            Link(destination: NahjLink.url(NahjApprovalLink.destination(ref.id))) {
                Text(arabic ? "افتح" : "Open").font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(NahjPalette.tint))
                    .foregroundStyle(NahjPalette.deep)
            }
            .accessibilityLabel(arabic ? "افتح الطلب" : "Open request")
        }
    }

    // MARK: Families

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            if entry.briefing == nil || !entry.focus.showApprovals { quiet }
            else {
                countLine
                if let first = refs.first {
                    Text(NahjApprovalWords.kind(first, arabic: arabic)).font(.caption2.weight(.semibold))
                        .foregroundStyle(NahjPalette.tint).lineLimit(1).privacySensitive()
                }
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 6) {
            header
            if entry.briefing == nil || !entry.focus.showApprovals { quiet; Spacer(minLength: 0) }
            else {
                countLine
                ForEach(NahjApprovalsPage.slice(refs, page: page, perPage: perPage)) { row($0) }
                Spacer(minLength: 0)
                if family == .systemLarge, !refs.isEmpty {
                    Text(arabic ? "القرار من ورقة الطلب داخل نهج فقط." : "Decisions are made only in the request sheet in NAHJ.")
                        .font(.caption2).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }
}

private extension View {
    @ViewBuilder func approvalsBackground() -> some View {
        if #available(iOS 17.0, *) { self.containerBackground(for: .widget) { NahjPalette.field } }
        else { self.background(NahjPalette.field) }
    }
}
