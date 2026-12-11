import WidgetKit
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit

// MARK: - Live Activity: approvals waiting (Lock Screen, Dynamic Island, Apple Watch Smart Stack)
//
// The app's own green field with white text; the risk is coloured with DESIGN.md's night-mode amber and rose (and said
// in words and a symbol, never colour alone). Latin digits, and the direction of the language the state was written in,
// on every region. A count, a risk level, its general kind and an age only: no title, no name, no amount. A stale card
// says so and shows no old number as if it were current. The decision is never made here: «راجِع الآن» opens the app.

private func riskColor(_ risk: Int) -> Color { risk >= 3 ? NahjPalette.rose : risk == 2 ? NahjPalette.amber : NahjPalette.tint }
private func riskSymbol(_ risk: Int) -> String { risk >= 3 ? "exclamationmark.octagon.fill" : risk == 2 ? "exclamationmark.triangle.fill" : "checkmark.seal.fill" }

private func spoken(_ s: NahjLiveState, stale: Bool) -> String {
    let ar = s.arabic
    if stale { return LiveSentence.join([NahjLiveWords.staleTitle(arabic: ar), NahjLiveWords.stale(arabic: ar)], english: !ar) }
    return LiveSentence.join([NahjLiveWords.title(s.pending, arabic: ar), NahjLiveWords.risk(s.risk, arabic: ar),
                              NahjLiveWords.kind(s.kind, arabic: ar) ?? ""], english: !ar)
}

/// How long the oldest request has waited, counting up. Without a readable time there is no timer rather than a wrong one.
@available(iOS 16.2, *)
private struct WaitTimer: View {
    let since: Date?
    var body: some View {
        if let since, since <= Date() {
            Text(since, style: .timer).monospacedDigit()
                .environment(\.locale, Locale(identifier: "en_US"))
                .environment(\.layoutDirection, .leftToRight)
        }
    }
}

@available(iOS 16.2, *)
private struct RiskChip: View {
    let risk: Int
    let arabic: Bool
    @Environment(\.isLuminanceReduced) private var dim
    var body: some View {
        Label(NahjLiveWords.risk(risk, arabic: arabic), systemImage: riskSymbol(risk))
            .font(.caption.weight(.semibold))
            .foregroundStyle(dim ? riskColor(risk) : NahjPalette.deep)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(LiveDim.background(riskColor(risk), dim)))
            .lineLimit(1).minimumScaleFactor(0.7)
            .privacySensitive()
    }
}

@available(iOS 16.2, *)
private struct ReviewButton: View {
    let state: NahjLiveState
    var body: some View {
        Link(destination: NahjLink.review(state.top)) {
            Label(NahjLiveWords.review(arabic: state.arabic), systemImage: "faceid")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(NahjPalette.deep)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(NahjPalette.tint))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

@available(iOS 16.2, *)
private struct LockScreenApprovals: View {
    let state: NahjLiveState
    let stale: Bool
    @Environment(\.isLuminanceReduced) private var dim
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: stale ? "clock.badge.exclamationmark" : riskSymbol(state.risk))
                    .font(.headline).foregroundStyle(stale ? NahjPalette.tint : riskColor(state.risk))
                    .accessibilityHidden(true)
                Text(stale ? NahjLiveWords.staleTitle(arabic: state.arabic) : NahjLiveWords.title(state.pending, arabic: state.arabic))
                    .font(.system(.title3, design: .rounded).weight(.heavy)).liveNumeric()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .privacySensitive()
                Spacer(minLength: 8)
                Text(state.arabic ? "نهج" : "NAHJ").font(.system(.caption2, design: .rounded).weight(.heavy)).foregroundStyle(.white.opacity(0.78))
            }
            if stale {
                Text(NahjLiveWords.stale(arabic: state.arabic)).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9)).lineLimit(2)
            } else {
                HStack(spacing: 8) {
                    RiskChip(risk: state.risk, arabic: state.arabic)
                    if let kind = NahjLiveWords.kind(state.kind, arabic: state.arabic) {
                        Text(kind).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                    }
                    Spacer(minLength: 0)
                }
            }
            HStack {
                if !stale, !typeSize.isAccessibilitySize, state.since != nil {
                    HStack(spacing: 6) {
                        Text(NahjLiveWords.oldest(arabic: state.arabic)).font(.caption).foregroundStyle(.white.opacity(0.78))
                        WaitTimer(since: state.since).font(.system(.callout, design: .rounded).weight(.bold))
                            .frame(maxWidth: 90, alignment: .leading)
                    }
                }
                Spacer(minLength: 8)
                ReviewButton(state: state)
            }
        }
        .foregroundStyle(LiveDim.color(.white, dim))
        .padding(14)
        .background { if dim { Color.black } else { NahjPalette.field } }
        .liveDirection(english: !state.arabic)
        .liveTypeCap()
        // One sentence for the words; the button stays its own element.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: spoken(state, stale: stale)))
    }
}

/// Apple Watch Smart Stack and CarPlay: the count and the risk, large enough to read at a glance.
@available(iOS 16.2, *)
private struct SmallApprovals: View {
    let state: NahjLiveState
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(stale ? NahjLiveWords.staleTitle(arabic: state.arabic) : NahjLiveWords.title(state.pending, arabic: state.arabic))
                .font(.headline).liveNumeric().lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
            if stale {
                Text(NahjLiveWords.stale(arabic: state.arabic)).font(.caption2).lineLimit(2).minimumScaleFactor(0.8)
            } else {
                Label(NahjLiveWords.risk(state.risk, arabic: state.arabic), systemImage: riskSymbol(state.risk))
                    .font(.caption.weight(.semibold)).foregroundStyle(riskColor(state.risk)).lineLimit(1).privacySensitive()
                if let kind = NahjLiveWords.kind(state.kind, arabic: state.arabic) {
                    Text(kind).font(.caption2).lineLimit(1).privacySensitive()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .foregroundStyle(.white)
        .liveDirection(english: !state.arabic)
        .liveTypeCap()
        .liveSpoken(spoken(state, stale: stale))
    }
}

@available(iOS 16.2, *)
private struct IslandCount: View {
    let state: NahjLiveState
    let stale: Bool
    var body: some View {
        Group {
            if stale { Image(systemName: "clock.badge.exclamationmark") }
            else { Text(verbatim: String(state.pending)).font(.system(.caption, design: .rounded).weight(.bold)).liveNumeric().privacySensitive() }
        }
        .foregroundStyle(stale ? NahjPalette.tint : riskColor(state.risk))
        .liveDirection(english: !state.arabic)
        .accessibilityLabel(Text(verbatim: spoken(state, stale: stale)))
    }
}

@available(iOS 16.2, *)
struct NahjApprovalsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NahjLiveAttributes.self) { context in
            LiveFamily {
                SmallApprovals(state: context.state, stale: context.isStale)
            } full: {
                LockScreenApprovals(state: context.state, stale: context.isStale)
            }
            .activityBackgroundTint(NahjPalette.deep)
            .activitySystemActionForegroundColor(NahjPalette.tint)
            .widgetURL(NahjLink.url("today"))
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: stale ? "clock.badge.exclamationmark" : riskSymbol(s.risk))
                            .foregroundStyle(stale ? NahjPalette.tint : riskColor(s.risk))
                        if !stale {
                            Text(verbatim: String(s.pending)).font(.system(.title2, design: .rounded).weight(.heavy))
                                .liveNumeric().foregroundStyle(.white).privacySensitive()
                        }
                    }
                    .padding(.leading, 4)
                    .liveDirection(english: !s.arabic)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: spoken(s, stale: stale)))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if s.since != nil && !stale {
                        VStack(alignment: .trailing, spacing: 0) {
                            WaitTimer(since: s.since).font(.system(.title3, design: .rounded).weight(.heavy)).foregroundStyle(.white)
                                .frame(maxWidth: 110, alignment: .trailing).minimumScaleFactor(0.6).lineLimit(1)
                            Text(NahjLiveWords.oldest(arabic: s.arabic)).font(.caption2).foregroundStyle(.white.opacity(0.78))
                        }
                        .padding(.trailing, 4)
                        .liveDirection(english: !s.arabic)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 8) {
                        if stale {
                            Text(NahjLiveWords.stale(arabic: s.arabic)).font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                        } else {
                            RiskChip(risk: s.risk, arabic: s.arabic)
                            if let kind = NahjLiveWords.kind(s.kind, arabic: s.arabic) {
                                Text(kind).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                            }
                        }
                        Spacer(minLength: 8)
                        ReviewButton(state: s)
                    }
                    .liveDirection(english: !s.arabic)
                    .liveTypeCap()
                }
            } compactLeading: {
                Image(systemName: stale ? "checkmark.seal" : riskSymbol(s.risk))
                    .foregroundStyle(stale ? NahjPalette.tint : riskColor(s.risk))
                    .accessibilityLabel(Text(verbatim: s.arabic ? "نهج" : "NAHJ"))
            } compactTrailing: {
                IslandCount(state: s, stale: stale)
            } minimal: {
                IslandCount(state: s, stale: stale)
            }
            .keylineTint(stale ? NahjPalette.tint : riskColor(s.risk))
            .widgetURL(NahjLink.url("today"))
        }
        .liveSmallFamily()
    }
}
#endif
