import WidgetKit
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit

// MARK: - Live Activity: approvals waiting (Lock Screen, Dynamic Island compact / expanded / minimal)
//
// The app's own green field and pale-green tint, white text on both (contrast above 4.5:1). Digits are Latin whatever
// the language; the layout direction follows the language the app wrote the state in. Counts and a risk level only:
// no case title, no contact, no action name.

private enum LiveText {
    static func title(_ ar: Bool) -> String { ar ? "اعتمادات تنتظرك" : "Approvals waiting" }
    static func waiting(_ n: Int, _ ar: Bool) -> String {
        if ar {
            switch n {
            case 1: return "طلب واحد ينتظرك"
            case 2: return "طلبان ينتظرانك"
            case 3...10: return "\(n) طلبات تنتظرك"
            default: return "\(n) طلبًا ينتظرك"
            }
        }
        return n == 1 ? "1 request needs you" : "\(n) requests need you"
    }
    static func oldest(_ ar: Bool) -> String { ar ? "أقدم طلب" : "Oldest" }
    static func risk(_ r: Int, _ ar: Bool) -> String {
        switch r {
        case 3: return ar ? "خطورة حرجة" : "Critical risk"
        case 2: return ar ? "خطورة عالية" : "High risk"
        case 1: return ar ? "خطورة متوسطة" : "Medium risk"
        default: return ar ? "خطورة منخفضة" : "Low risk"
        }
    }
    static func riskSymbol(_ r: Int) -> String { r >= 2 ? "exclamationmark.triangle.fill" : "checkmark.shield.fill" }
}

@available(iOS 16.2, *)
private struct LiveBadge: View {
    var body: some View {
        Image(systemName: "checkmark.seal.fill")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(NahjPalette.deep)
            .frame(width: 30, height: 30)
            .background(Circle().fill(NahjPalette.tint))
            .accessibilityHidden(true)
    }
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
    var body: some View {
        Label(LiveText.risk(risk, arabic), systemImage: LiveText.riskSymbol(risk))
            .font(.caption.weight(.semibold))
            .foregroundStyle(NahjPalette.deep)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(NahjPalette.tint))
            .lineLimit(1).minimumScaleFactor(0.7)
    }
}

@available(iOS 16.2, *)
private struct LockScreenApprovals: View {
    let state: NahjLiveState
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                LiveBadge()
                Text(LiveText.title(state.arabic)).font(.system(.subheadline, design: .rounded).weight(.bold)).foregroundStyle(NahjPalette.tint)
                Spacer(minLength: 8)
                Text(state.arabic ? "نهج" : "NAHJ").font(.system(.caption2, design: .rounded).weight(.heavy)).foregroundStyle(.white.opacity(0.78))
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: String(state.pending))
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy)).monospacedDigit()
                Text(LiveText.waiting(state.pending, state.arabic))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                    .lineLimit(2).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
            }
            HStack(alignment: .center) {
                RiskChip(risk: state.risk, arabic: state.arabic)
                Spacer(minLength: 8)
                if state.since != nil && !stale {
                    HStack(spacing: 6) {
                        Text(LiveText.oldest(state.arabic)).font(.caption).foregroundStyle(.white.opacity(0.78))
                        WaitTimer(since: state.since).font(.system(.callout, design: .rounded).weight(.bold)).foregroundStyle(.white)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(NahjPalette.field)
        .environment(\.layoutDirection, state.arabic ? .rightToLeft : .leftToRight)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .combine)
    }
}

@available(iOS 16.2, *)
struct NahjApprovalsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NahjLiveAttributes.self) { context in
            LockScreenApprovals(state: context.state, stale: context.isStale)
                .activityBackgroundTint(NahjPalette.deep)
                .activitySystemActionForegroundColor(NahjPalette.tint)
                .widgetURL(NahjLink.url("today"))
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        LiveBadge()
                        Text(verbatim: String(s.pending)).font(.system(.title2, design: .rounded).weight(.heavy)).monospacedDigit().foregroundStyle(.white)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if s.since != nil && !stale {
                        VStack(alignment: .trailing, spacing: 0) {
                            WaitTimer(since: s.since).font(.system(.title3, design: .rounded).weight(.heavy)).foregroundStyle(.white)
                                .frame(maxWidth: 110, alignment: .trailing).minimumScaleFactor(0.6).lineLimit(1)
                            Text(LiveText.oldest(s.arabic)).font(.caption2).foregroundStyle(.white.opacity(0.78))
                        }
                        .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(LiveText.waiting(s.pending, s.arabic)).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 8)
                        RiskChip(risk: s.risk, arabic: s.arabic)
                    }
                    .environment(\.layoutDirection, s.arabic ? .rightToLeft : .leftToRight)
                }
            } compactLeading: {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(NahjPalette.tint)
            } compactTrailing: {
                Text(verbatim: String(s.pending)).font(.system(.caption, design: .rounded).weight(.bold)).monospacedDigit().foregroundStyle(NahjPalette.tint)
            } minimal: {
                Text(verbatim: String(s.pending)).font(.system(.caption, design: .rounded).weight(.bold)).monospacedDigit().foregroundStyle(NahjPalette.tint)
            }
            .keylineTint(NahjPalette.tint)
            .widgetURL(NahjLink.url("today"))
        }
    }
}
#endif
