import SwiftUI

// MARK: - One screen (level ب), the crown scrolls it
//
// The person who decides: the count that waits for them (the hero), the emergency stop and escalated tasks when there are
// any, then the waiting requests by general kind and age only, and «افتح على الآيفون». Nothing is decided here.
// An employee: their task's progress (the hero) and their request's track: sent, then the decision in one word.
// Nothing redraws each second: the ages move once a minute; Always-On keeps the number and drops the list.

struct NahjRootView: View {
    @ObservedObject private var receiver = WatchReceiver.shared
    @Environment(\.scenePhase) private var scenePhase
    private let text = NahjWristText.current

    var body: some View {
        TimelineView(.everyMinute) { context in
            NahjScreen(snapshot: receiver.snapshot, now: context.date, text: text)
        }
        .tint(NahjWristStyle.moss)
        .watchKitTheme(NahjWristStyle.theme)
        .watchLanguage(arabic: text.arabic)
        .onAppear { receiver.ask() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { receiver.ask() } }
        .onChange(of: receiver.snapshot) { _, _ in NahjWristHaptics.shared.check() }
    }
}

private struct NahjScreen: View {
    let snapshot: WatchSnapshot?
    let now: Date
    let text: NahjWristText
    private let handoff = WatchHandoff.activityType(bundleID: "com.dralfailakawi.nahj")

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch NahjWrist.face(snapshot, at: now) {
                    case .waiting(let n, let emergency, let escalated):
                        DeciderCard(snapshot: snapshot, count: n, emergency: emergency, escalated: escalated, now: now, text: text)
                        WatchOpenOnPhone(route: "today", activityType: handoff, words: text.kit)
                        Text(text.decideOnPhone).font(.caption2).foregroundStyle(.secondary)
                    case .mine(let percent, let stage):
                        EmployeeCard(percent: percent, stage: stage, text: text)
                        WatchOpenOnPhone(route: "work", activityType: handoff, words: text.kit)
                    case .state(let day):
                        if let lines = text.card(for: day, now: now, zone: snapshot?.timeZone ?? .current) {
                            WatchKitStateCard(symbol: NahjWristStyle.symbol(for: day), lines: lines)
                        }
                        if case .stale = day { WatchOpenOnPhone(route: "today", activityType: handoff, words: text.kit) }
                    }
                    if let s = snapshot, s.status == .signedIn, NahjWrist.isTrusted(s, at: now) {
                        WatchKitUpdatedLine(readAt: s.readAt, now: now, zone: s.timeZone, words: text.kit)
                    }
                    WatchKitQuietHoursLink(arabic: text.kit.arabic)
                }
                .padding(.horizontal, 2)
            }
            .navigationTitle(text.appName)
            .containerBackground(NahjWristStyle.field, for: .navigation)
        }
    }
}

// MARK: The person who decides

private struct DeciderCard: View {
    let snapshot: WatchSnapshot?
    let count: Int
    let emergency: Bool
    let escalated: Int
    let now: Date
    let text: NahjWristText
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.watchKitTheme) private var theme

    var body: some View {
        let facts = NahjWrist.facts(of: snapshot)
        let rows = NahjWrist.rows(of: snapshot)
        VStack(alignment: .leading, spacing: 8) {
            if emergency {
                VStack(alignment: .leading, spacing: 2) {
                    Label(text.emergencyOn, systemImage: NahjWristStyle.emergencySymbol)
                        .font(.footnote.weight(.semibold)).foregroundStyle(theme.late)
                    if facts.skillsStopped > 0 {
                        Text(text.skillsStopped(facts.skillsStopped)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(text.waitingTitle).font(.caption2.weight(.semibold)).foregroundStyle(theme.accent)
                if count > 0 {
                    WatchCountBadge(count: count, oldestAge: NahjWrist.oldest(of: snapshot).map { now.timeIntervalSince($0) })
                } else {
                    Text(text.nothing).font(.headline)
                }
            }
            if escalated > 0 {
                Label(text.escalated(escalated), systemImage: NahjWristStyle.escalatedSymbol)
                    .font(.footnote).foregroundStyle(theme.near)
            }
            // Always-On keeps the number only.
            if !dimmed, !rows.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 6) {
                            Circle().fill(NahjWristStyle.color(risk: row.risk)).frame(width: 7, height: 7)
                                .accessibilityLabel(text.risk(row.risk))
                            Text(text.kind(row.kind)).font(.footnote).lineLimit(1)
                            Spacer(minLength: 4)
                            if let asked = row.askedAt {
                                Text(text.age(now.timeIntervalSince(asked))).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                    let more = NahjWrist.beyond(of: snapshot)
                    if more > 0 { Text(text.more(more)).font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.card) }
    }
}

// MARK: The employee

private struct EmployeeCard: View {
    let percent: Int?
    let stage: NahjRequestStage
    let text: NahjWristText
    @Environment(\.watchKitTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let percent {
                Text(text.myTaskTitle).font(.caption2.weight(.semibold)).foregroundStyle(theme.accent)
                HStack(spacing: 8) {
                    Gauge(value: Double(percent), in: 0...100) { EmptyView() }
                        .gaugeStyle(.accessoryCircularCapacity).tint(theme.accent)
                    Text(verbatim: "\(percent)%")
                        .font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(theme.highlight).clockDirection()
                }
            }
            if stage != .none {
                Text(text.requestTitle).font(.caption2.weight(.semibold)).foregroundStyle(theme.accent)
                // Two stations: sent, then the decision. The decision lights only when it has come.
                WatchApprovalTrackView(track: WatchApprovalTrack(count: 2, current: 1,
                                                                 returned: stage == .rejected, finished: stage == .approved))
                HStack {
                    Text(text.sent).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text(text.decision).font(.caption2).foregroundStyle(.secondary)
                }
                Text(text.stage(stage)).font(.headline)
                    .foregroundStyle(stage == .rejected ? theme.late : (stage == .approved ? theme.comfortable : theme.highlight))
            } else if percent == nil {
                Text(text.stage(.none)).font(.headline)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.card) }
    }
}
