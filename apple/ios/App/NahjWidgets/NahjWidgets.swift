import WidgetKit
import SwiftUI

@main
struct NahjWidgetsBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 17.0, *) { NahjQuickAccessWidget() }
        NahjNowWidget()
        NahjApprovalsWidget()
        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) { NahjApprovalsLiveActivity() }
        #endif
        if #available(iOS 18.0, *) { NahjApprovalsControl() }
    }
}

/// Control Center, the Lock Screen and the Action button: «طلبات الاعتماد» opens the most urgent request's sheet in the
/// app. A fixed label (no count, no case): the control is visible on a locked phone.
@available(iOS 18.0, *)
struct NahjApprovalsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "NahjApprovalsControl") {
            ControlWidgetButton(action: OpenNahjApprovalsIntent()) {
                Label("طلبات الاعتماد", systemImage: "checkmark.shield")
            }
        }
        .displayName("طلبات الاعتماد")
        .description("يفتح أهم طلب اعتماد ينتظرك في نهج.")
    }
}

struct NahjEntry: TimelineEntry {
    let date: Date
    let state: NahjGlanceState
    var page = 0
    var relevance: TimelineEntryRelevance? {
        guard case .reading(let g, .fresh, _) = state, g.active else { return nil }
        if g.health?.paused == true { return TimelineEntryRelevance(score: 90) }
        return TimelineEntryRelevance(score: Float(40 + 10 * (g.approvals?.risk ?? 0)))
    }
}

/// One source for every widget: the server's reading (renewed here), or the app's own briefing until there is one.
enum NahjTimeline {
    static func current(now: Date = Date()) -> (reading: NahjGlance, checkedAt: Date)? {
        NahjGlance.current(saved: GlanceSource<NahjGlance>.nahj.saved, briefing: NahjShared.readBriefing(), now: now)
    }

    static func entry(now: Date = Date(), preview: Bool = false) -> NahjEntry {
        var found = current(now: now)
        if found == nil, preview { found = (sample, now) }
        if let f = found { found = (f.reading.masked(showApprovals: NahjShared.readFocus().showApprovals), f.checkedAt) }
        var page = 0
        if #available(iOS 17.0, *) { page = NahjApprovalsWidgetPage.current(owner: NahjShared.readBriefing()?.account) }
        return NahjEntry(date: now, state: .of(found, now: now), page: page)
    }

    static func timeline() async -> Timeline<NahjEntry> {
        let answer = await GlanceSource<NahjGlance>.nahj.renew()
        let now = Date(), first = entry(now: now)
        var updated: Date?
        if case .reading(_, _, let at) = first.state { updated = at }
        // The ages move on by themselves, and the two moments at which the reading stops claiming to be current are entries.
        let quarters = (1...8).map { now.addingTimeInterval(Double($0) * 900) }
        let entries = GlanceSchedule.dates(now: now, updatedAt: updated, limits: NahjGlance.limits, moments: quarters).map { date -> NahjEntry in
            var state = first.state
            if case .reading(let g, _, let at) = state { state = .reading(g, age: NahjGlance.limits.age(of: at, at: date), checkedAt: at) }
            return NahjEntry(date: date, state: state, page: first.page)
        }
        let active = first.state.shown?.active ?? false
        return Timeline(entries: entries, policy: .after(GlanceSchedule.reload(now: now, active: active, failed: answer == .failed)))
    }

    static var sample: NahjGlance {
        let en = !NahjShared.deviceIsArabic
        let now = Int(Date().timeIntervalSince1970)
        return NahjGlance(english: en,
            approvals: .init(n: 3, risk: 2, since: now - 7200, items: [
                .init(id: "a", kind: "refund", risk: 2, since: now - 7200), .init(id: "b", kind: "external", risk: 1, since: now - 1500),
                .init(id: "c", kind: "other", risk: 0, since: now - 300)]),
            work: .init(open: 4, escalated: 1, next: .init(code: "WK-104", label: en ? "Price quote" : "إصدار عرض سعر", state: "escalated")),
            health: .init(running: 6, stopped: 1, paused: false))
    }
}

struct NahjProvider: TimelineProvider {
    func placeholder(in context: Context) -> NahjEntry {
        NahjEntry(date: Date(), state: .reading(NahjTimeline.sample, age: .fresh, checkedAt: Date()))
    }
    func getSnapshot(in context: Context, completion: @escaping (NahjEntry) -> Void) {
        completion(NahjTimeline.entry(preview: context.isPreview))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NahjEntry>) -> Void) {
        Task { completion(await NahjTimeline.timeline()) }
    }
}

/// iOS 26 and later: the system hands the widgets their own push token; the next reading carries it to the server.
@available(iOS 26.0, *)
struct NahjWidgetPush: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        // Like GlancePush.changed, through `renew` so a refused key takes the old numbers with it.
        let source = GlanceSource<NahjGlance>.nahj
        source.vault.set(.push, text: pushInfo.token.map { String(format: "%02x", $0) }.joined())
        Task { _ = await source.renew() }
    }
}

extension WidgetConfiguration {
    func nahjPush() -> some WidgetConfiguration {
        if #available(iOS 26.0, *) { return pushHandler(NahjWidgetPush.self) }
        return self
    }
}

private extension View {
    /// iOS 17+: containerBackground for every size (clear on the Lock Screen). iOS 16: a padded background on the Home Screen sizes only.
    @ViewBuilder func fieldBackground(_ family: WidgetFamily, _ ink: NahjInk) -> some View {
        let isAccessory = family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular
        if #available(iOS 17.0, *) {
            if isAccessory { self.containerBackground(for: .widget) { Color.clear } }
            else { self.containerBackground(for: .widget) { NahjGlass(ink: ink) } }
        } else {
            if isAccessory { self } else { self.padding(14).background(NahjGlass(ink: ink)) }
        }
    }
}

/// The Home Screen's light or dark, and whether the system has taken the colours away.
struct NahjInked<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.widgetFamily) private var family
    let content: (NahjInk, WidgetFamily) -> Content
    var body: some View {
        let ink = NahjInk(light: scheme == .light && mode == .fullColor, plain: mode != .fullColor)
        content(ink, family).fieldBackground(family, ink)
    }
}

func nahjFaceSize(_ family: WidgetFamily) -> NahjFaceSize {
    switch family {
    case .systemMedium: return .medium
    case .systemLarge: return .large
    default: return .small
    }
}

var nahjDeviceEnglish: Bool { !NahjShared.deviceIsArabic }

/// What the Lock Screen says when there is no number to show.
private func nahjLockWords(_ state: NahjGlanceState) -> String {
    let en = state.english ?? nahjDeviceEnglish
    if state == .signedOut { return en ? "Open NAHJ" : "افتح نهج" }
    return en ? "Old reading" : "قراءة قديمة"
}

/// «ما عملي اليوم؟»
struct NahjNowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NahjNow", provider: NahjProvider()) { entry in
            NahjNowView(entry: entry).widgetURL(NahjLink.url("work"))
        }
        .configurationDisplayName("عملي اليوم · My work")
        .description("المهمة التالية وكم بقي. · Your next case and what is left.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
        .accountCarPlayPolicy()
        .nahjPush()
    }
}

struct NahjNowView: View {
    let entry: NahjEntry
    private var en: Bool { entry.state.english ?? nahjDeviceEnglish }

    var body: some View {
        NahjInked { ink, family in
            Group {
                switch family {
                case .accessoryInline: inline
                case .accessoryCircular: circular
                case .accessoryRectangular: rectangular
                default:
                    NahjWorkFace(state: entry.state, now: entry.date, size: nahjFaceSize(family), ink: ink, deviceEnglish: nahjDeviceEnglish)
                        .privacySensitive(entry.state != .signedOut)
                }
            }
            .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        }
    }

    private var work: NahjGlanceWork? { entry.state.old ? nil : entry.state.shown?.work }

    @ViewBuilder private var inline: some View {
        if let w = work { Label(NahjGlanceWords.open(w.open, english: en), systemImage: "list.bullet").privacySensitive() }
        else { Text(nahjLockWords(entry.state)) }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let w = work {
                VStack(spacing: 0) {
                    Text(verbatim: "\(w.open)").font(.title3.weight(.bold).monospacedDigit()).minimumScaleFactor(0.6)
                    Image(systemName: "list.bullet").font(.caption2)
                }
                .privacySensitive().widgetAccentable()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: NahjGlanceWords.open(w.open, english: en)))
            } else { Image(systemName: "circle.dashed").accessibilityLabel(Text(nahjLockWords(entry.state))) }
        }
    }

    /// Counts and a state word only: no code and no procedure name on the Lock Screen.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let w = work {
                Text(en ? "My work" : "عملي اليوم").font(.caption2.weight(.semibold)).widgetAccentable()
                Text(NahjGlanceWords.open(w.open, english: en)).font(.headline).lineLimit(1).privacySensitive()
                if let next = w.next { Text(NahjGlanceWords.state(next.state, english: en)).font(.caption).lineLimit(1).privacySensitive() }
            } else { Text(nahjLockWords(entry.state)).font(.headline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// «هل الأتمتة بخير؟» (the kind stays, so a widget already on a Home Screen stays too).
@available(iOS 17.0, *)
struct NahjQuickAccessWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NahjQuickAccess", provider: NahjProvider()) { entry in
            NahjHealthView(entry: entry).widgetURL(NahjLink.url("control"))
        }
        .configurationDisplayName("حال الأتمتة · Automation")
        .description("المهارات العاملة والموقوفة والإيقاف الطارئ. · Running and stopped skills, and the emergency stop.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .accountCarPlayPolicy()
        .nahjPush()
    }
}

struct NahjHealthView: View {
    let entry: NahjEntry
    var body: some View {
        NahjInked { ink, family in
            NahjHealthFace(state: entry.state, now: entry.date, size: nahjFaceSize(family), ink: ink, deviceEnglish: nahjDeviceEnglish)
                .privacySensitive(entry.state != .signedOut)
        }
    }
}


/// CarPlay displays small widgets in a shared vehicle. Keep account-specific screens disfavored there.
extension WidgetConfiguration {
    func accountCarPlayPolicy() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) {
            return disfavoredLocations(carPlayAccountLocations, for: [.systemSmall])
        }
        return self
    }
}

@available(iOS 17.0, *)
private var carPlayAccountLocations: [WidgetLocation] {
    if #available(iOS 26.0, *) { return [.carPlay] }
    return []
}
