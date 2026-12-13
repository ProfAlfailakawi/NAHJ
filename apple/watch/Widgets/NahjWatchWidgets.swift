import RelevanceKit
import SwiftUI
import WidgetKit

// MARK: - Complications and the Smart Stack
//
// Both widgets read the reading the watch app keeps in the shared keychain item (WatchVault): no network, no App Group.
// The face says one thing: «بانتظارك: 4» for the person who decides, «مهمتي: 60%» (or the request's stage) for an employee,
// else the state's short line. The timeline moves when the reading turns old (three hours) and at midnight; a new reading
// reloads it. The Smart Stack card rises with the emergency stop, escalated tasks, a count that waits, or a fresh decision.

@main
struct NahjWatchWidgets: WidgetBundle {
    var body: some Widget {
        NahjFaceComplication()
        NahjStackWidget()
    }
}

struct NahjEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot?
    let relevance: TimelineEntryRelevance?
}

struct NahjProvider: TimelineProvider {
    func placeholder(in context: Context) -> NahjEntry {
        NahjEntry(date: Date(), snapshot: NahjWristSample.snapshot("decider", at: Date()), relevance: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (NahjEntry) -> Void) {
        let now = Date()
        let kept = WatchVault.read()
        completion(NahjEntry(date: now, snapshot: context.isPreview && kept == nil ? NahjWristSample.snapshot("decider", at: now) : kept, relevance: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NahjEntry>) -> Void) {
        let now = Date()
        guard let s = WatchVault.read() else {
            completion(Timeline(entries: [NahjEntry(date: now, snapshot: nil, relevance: nil)], policy: .never))
            return
        }
        let entries = NahjWrist.timelineDates(s, from: now).map { date in
            NahjEntry(date: date, snapshot: s, relevance: TimelineEntryRelevance(score: NahjWrist.relevance(s, at: date)))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    func relevance() async -> WidgetRelevance<Void> {
        WidgetRelevance(NahjWrist.relevantSpans(WatchVault.read(), from: Date()).map { span in
            if #available(watchOS 26.0, *) { return WidgetRelevanceAttribute(context: .date(interval: span, kind: .scheduled)) }
            return WidgetRelevanceAttribute(context: .date(from: span.start, to: span.end))
        })
    }
}

struct NahjFaceComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NahjWristKinds.face, provider: NahjProvider()) { entry in
            FaceView(entry: entry)
        }
        .configurationDisplayName(NahjWristText.current.faceName)
        .description(NahjWristText.current.faceDescription)
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct NahjStackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NahjWristKinds.stack, provider: NahjProvider()) { entry in
            StackView(entry: entry)
        }
        .configurationDisplayName(NahjWristText.current.stackName)
        .description(NahjWristText.current.stackDescription)
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - What an entry says

private struct Glance {
    let face: NahjFace
    let snapshot: WatchSnapshot?
    let date: Date
    let text = NahjWristText.current

    init(_ entry: NahjEntry) {
        face = NahjWrist.face(entry.snapshot, at: entry.date)
        snapshot = entry.snapshot
        date = entry.date
    }

    var symbol: String {
        switch face {
        case .waiting(_, let emergency, _): return emergency ? NahjWristStyle.emergencySymbol : NahjWristStyle.waitingSymbol
        case .mine: return NahjWristStyle.taskSymbol
        case .state(let day): return NahjWristStyle.symbol(for: day)
        }
    }

    /// The one line a face may carry.
    var line: String {
        switch face {
        case .waiting(let n, _, _): return text.waitingFor(n)
        case .mine(let percent, let stage): return text.mineLine(percent: percent, stage: stage)
        case .state(let day): return text.shortLine(for: day)
        }
    }

    /// The second line of the rectangular face and the Smart Stack card: the emergency stop, escalated tasks, the request's
    /// stage, or the time of the last update on an old reading.
    var detail: String? {
        switch face {
        case .waiting(_, let emergency, let escalated):
            if emergency { return text.emergencyOn }
            if escalated > 0 { return text.escalated(escalated) }
            return nil
        case .mine(let percent, let stage):
            return percent != nil && stage != .none ? text.stage(stage) : nil
        case .state(.stale(let read)):
            return text.lastUpdate(text.kit.when(read, now: date, zone: snapshot?.timeZone ?? .current))
        case .state:
            return nil
        }
    }

    /// A big short value for the circle and the corner: the count, or the percent.
    var number: String? {
        switch face {
        case .waiting(let n, _, _): return WatchWaiting.shown(n)
        case .mine(let percent, _): return percent.map { "\($0)%" }
        case .state: return nil
        }
    }

    var percent: Int? { if case .mine(let p, _) = face { return p }; return nil }

    /// The colour of the mark: rose while the emergency stop is on, amber with escalated tasks, the moss otherwise.
    var tint: Color {
        if case .waiting(_, let emergency, let escalated) = face {
            if emergency { return NahjWristStyle.rose }
            if escalated > 0 { return NahjWristStyle.amber }
        }
        return NahjWristStyle.moss
    }
}

struct FaceView: View {
    let entry: NahjEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let g = Glance(entry)
        content(g)
            .watchLanguage(arabic: g.text.arabic)
            .containerBackground(for: .widget) { NahjWristStyle.field }
    }

    @ViewBuilder
    private func content(_ g: Glance) -> some View {
        switch family {
        case .accessoryCircular:
            if let p = g.percent {
                Gauge(value: Double(p), in: 0...100) {
                    Image(systemName: g.symbol)
                } currentValueLabel: {
                    Text(verbatim: String(p)).monospacedDigit()
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(g.tint)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: g.symbol).font(.system(size: 10)).foregroundStyle(g.tint).widgetAccentable()
                        if let n = g.number {
                            Text(verbatim: n).font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
                        }
                    }
                }
            }
        case .accessoryCorner:
            Text(verbatim: g.number ?? "·")
                .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                .widgetCurvesContent()
                .widgetLabel { Text(g.line) }
        case .accessoryInline:
            Text(g.line)
        default:
            RectLines(g: g)
        }
    }
}

struct StackView: View {
    let entry: NahjEntry

    var body: some View {
        let g = Glance(entry)
        RectLines(g: g)
            .watchLanguage(arabic: g.text.arabic)
            .containerBackground(for: .widget) { NahjWristStyle.field }
    }
}

/// Up to three lines: the app with its mark, the one line, and the detail.
private struct RectLines: View {
    let g: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(g.text.appName, systemImage: g.symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(g.tint)
                .widgetAccentable()
                .lineLimit(1)
            Text(g.line).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            if let d = g.detail {
                Text(d).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
