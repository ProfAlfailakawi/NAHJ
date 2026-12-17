import WidgetKit
import SwiftUI
import AppIntents

// MARK: - «ماذا ينتظر قراري؟»: the seal that waits
//
// Kinds from a closed list, risk and age; never a case title, a contact or an amount. Nothing here decides anything:
// «راجِع» and «افتح» open the request's sheet in the app, the arrows only flip the widget's own page. A Focus whose
// filter hides approvals empties it.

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
        let owner = NahjShared.readBriefing()?.account
        let next = NahjApprovalsPage.step(NahjApprovalsWidgetPage.current(owner: owner), by: step,
                                          count: NahjTimeline.current()?.reading.approvals?.items.count ?? 0, perPage: perPage)
        NahjApprovalsWidgetPage.set(next, owner: owner)
        return .result()
    }
}

struct NahjApprovalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NahjApprovals", provider: NahjProvider()) { entry in
            NahjApprovalsView(entry: entry)
        }
        .configurationDisplayName("اعتمادات تنتظرك · Approvals")
        .description("كم ينتظر قرارك، وأعلى خطورة، وعمر الأقدم. · What waits for your decision.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .accountCarPlayPolicy()
        .nahjPush()
    }
}

struct NahjApprovalsView: View {
    let entry: NahjEntry
    private var en: Bool { entry.state.english ?? nahjDeviceEnglish }
    private var waiting: NahjGlanceApprovals? { entry.state.old ? nil : entry.state.shown?.approvals }

    var body: some View {
        NahjInked { ink, family in
            Group {
                switch family {
                case .accessoryInline:
                    if let a = waiting { Label(NahjGlanceWords.waiting(a.n, english: en), systemImage: "checkmark.seal").privacySensitive() }
                    else { Text(en ? "Open NAHJ" : "افتح نهج") }
                case .accessoryCircular: circular
                case .accessoryRectangular: rectangular
                default:
                    let size = nahjFaceSize(family)
                    NahjApprovalsFace(state: entry.state, now: entry.date, size: size, ink: ink, deviceEnglish: nahjDeviceEnglish,
                                      page: page(size), pager: size == .large ? pager(size, ink) : nil)
                        .privacySensitive(entry.state != .signedOut)
                }
            }
            .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        }
        // Small opens the most urgent request's sheet; larger sizes have their own links and the rest opens «اليوم».
        .widgetURL(entry.state.shown?.approvals?.items.first.map { NahjLink.url(NahjApprovalLink.destination($0.id)) } ?? NahjLink.url("today"))
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let a = waiting {
                VStack(spacing: 0) {
                    Text(verbatim: "\(a.n)").font(.title3.weight(.bold).monospacedDigit()).minimumScaleFactor(0.6)
                    Image(systemName: "checkmark.seal").font(.caption2)
                }
                .privacySensitive().widgetAccentable()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: NahjGlanceWords.waiting(a.n, english: en)))
            } else { Image(systemName: "seal").accessibilityLabel(Text(en ? "Open NAHJ" : "افتح نهج")) }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let a = waiting {
                Label(NahjGlanceWords.waiting(a.n, english: en), systemImage: "checkmark.seal").font(.headline).lineLimit(2)
                    .minimumScaleFactor(0.8).privacySensitive().widgetAccentable()
                if a.n > 0 {
                    Text([NahjGlanceWords.risk(a.risk, english: en), NahjGlanceWords.age(since: a.since, now: entry.date, english: en)]
                            .compactMap { $0 }.joined(separator: " · ")).font(.caption).lineLimit(1).privacySensitive()
                }
            } else {
                Text(entry.state == .signedOut ? (en ? "Open NAHJ" : "افتح نهج")
                     : entry.state.shown?.hiddenByFocus == true ? (en ? "Hidden in this Focus" : "مخفية في هذا التركيز")
                     : entry.state.shown != nil && !entry.state.old ? (en ? "Open NAHJ" : "افتح نهج") : (en ? "Old reading" : "قراءة قديمة"))
                    .font(.headline).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pages(_ size: NahjFaceSize) -> Int {
        NahjApprovalsPage.pages(count: entry.state.shown?.approvals?.items.count ?? 0, perPage: NahjApprovalsFace.perPage(size))
    }
    private func page(_ size: NahjFaceSize) -> Int { max(0, min(entry.page, pages(size) - 1)) }

    private func pager(_ size: NahjFaceSize, _ ink: NahjInk) -> AnyView? {
        let count = pages(size), per = NahjApprovalsFace.perPage(size)
        guard count > 1 else { return nil }
        if #available(iOS 17.0, *) {
            return AnyView(HStack(spacing: 6) {
                Button(intent: NahjApprovalsPageIntent(step: -1, perPage: per)) { Image(systemName: en ? "chevron.left" : "chevron.right") }
                    .accessibilityLabel(en ? "Previous" : "السابق")
                Text(verbatim: "\(page(size) + 1)/\(count)").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(ink.muted)
                Button(intent: NahjApprovalsPageIntent(step: 1, perPage: per)) { Image(systemName: en ? "chevron.right" : "chevron.left") }
                    .accessibilityLabel(en ? "Next" : "التالي")
            }
            .buttonStyle(.plain).font(.caption.weight(.bold)).foregroundStyle(ink.accent))
        }
        return nil
    }
}
