import WidgetKit
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit
import AppIntents

// MARK: - Live Activity: NAHJ's one card (Lock Screen, Dynamic Island, Always-On, Apple Watch Smart Stack, StandBy)
//
// The widget draws a `NahjLiveFace` (Shared/NahjLiveFace.swift) with the shared views (Shared/NahjLiveFaceView.swift) and adds
// only what belongs to the system: the background, the real buttons and the links. The app's own green field with white text;
// the risk and the urgency are coloured with DESIGN.md's night-mode amber and rose and said in words and a symbol, never colour
// alone. Latin digits and the direction of the language the state was written in on every region. Counts, words and a clock the
// system runs: no title, no name, no amount, no free text. A reading older than its stale date says so and shows no number as
// current. The decision is never made here: «راجِع الآن» opens the app, «افتح» opens the screen, «إخفاء» hides this card only.

@available(iOS 16.2, *)
private struct ReviewButton: View {
    let face: NahjLiveFace
    @Environment(\.isLuminanceReduced) private var dim
    var body: some View {
        let review = face.offersReview
        Link(destination: review ? NahjLink.review(face.top) : NahjLink.url(face.destination == "review" ? "today" : face.destination)) {
            Label(review ? NahjLiveWords.review(arabic: face.arabic) : NahjLiveFace.Words.open(face.arabic), systemImage: review ? "faceid" : "arrow.up.forward.app")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(dim ? NahjPalette.tint : NahjPalette.deep)
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(Capsule().fill(dim ? NahjPalette.tint.opacity(0.2) : NahjPalette.tint))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// «إخفاء»: this card goes and this moment is remembered as hidden. It changes nothing about any request, task or skill.
@available(iOS 17.0, *)
private struct HideButton: View {
    let arabic: Bool
    var body: some View {
        Button(intent: HideNahjLiveIntent()) {
            Text(NahjLiveFace.Words.hide(arabic)).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 10).padding(.vertical, 5)
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.2, *)
private struct Buttons: View {
    let face: NahjLiveFace
    var body: some View {
        HStack(spacing: 6) {
            ReviewButton(face: face)
            Spacer(minLength: 4)
            if !face.isFinal, #available(iOS 17.0, *) { HideButton(arabic: face.arabic) }
        }
    }
}

@available(iOS 16.2, *)
private struct LockScreenFace: View {
    let face: NahjLiveFace
    @Environment(\.isLuminanceReduced) private var dim
    var body: some View {
        NahjLiveFaceView(face: face, surface: dim ? .alwaysOn : .lockScreen) { Buttons(face: face) }
            .background { if dim { Color.black } else { NahjPalette.field } }
            .liveTypeCap()
    }
}

/// Apple Watch Smart Stack and CarPlay: the hero and the title, large enough to read at a glance.
@available(iOS 16.2, *)
private struct SmallFace: View {
    let face: NahjLiveFace
    var body: some View {
        NahjLiveFaceView(face: face, surface: .small).liveTypeCap()
    }
}

@available(iOS 16.2, *)
struct NahjApprovalsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NahjLiveAttributes.self) { context in
            let face = NahjLiveFace.make(state: context.state, now: Date(), stale: context.isStale)
            // Tinted and clear (best effort): the kit hands the system's rendering mode to the faces.
            LiveRenderStyleReader {
                LiveFamily {
                    SmallFace(face: face)
                } full: {
                    LockScreenFace(face: face)
                }
            }
            .activityBackgroundTint(NahjPalette.deep)
            .activitySystemActionForegroundColor(NahjPalette.tint)
            .widgetURL(face.destination == "review" ? NahjLink.url("today") : NahjLink.url(face.destination))
        } dynamicIsland: { context in
            let face = NahjLiveFace.make(state: context.state, now: Date(), stale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: face.symbol).foregroundStyle(NahjLiveTheme.color(face.tone))
                        if case let .number(n) = face.hero {
                            Text(verbatim: n).font(.system(.title2, design: .rounded).weight(.heavy)).liveNumeric().foregroundStyle(.white).privacySensitive()
                        }
                    }
                    .padding(.leading, 4)
                    .liveDirection(english: !face.arabic)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: face.spoken()))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        switch face.hero {
                        case let .timer(since):
                            NahjLiveClockText(since: since, now: nil).font(.system(.title3, design: .rounded).weight(.heavy)).foregroundStyle(.white)
                                .frame(maxWidth: 110, alignment: .trailing).minimumScaleFactor(0.6).lineLimit(1)
                        case let .word(word):
                            Text(verbatim: word).font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                        case .number:
                            if let timer = face.footTimer {
                                NahjLiveClockText(since: timer, now: nil).font(.system(.title3, design: .rounded).weight(.heavy)).foregroundStyle(.white)
                                    .frame(maxWidth: 110, alignment: .trailing).minimumScaleFactor(0.6).lineLimit(1)
                            }
                        }
                        if let caption = face.foot ?? face.caption { Text(verbatim: caption).font(.caption2).foregroundStyle(.white.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.7) }
                    }
                    .padding(.trailing, 4)
                    .liveDirection(english: !face.arabic)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveRenderStyleReader { VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            if let state = face.stateWord, !face.old { NahjLiveStatePill(text: state, symbol: face.symbol, tone: face.tone) }
                            if let flag = face.flag { Text(verbatim: flag).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).privacySensitive() }
                            if let chip = face.chip { NahjLiveChipView(text: chip, color: NahjLiveTheme.color(face.tone)) }
                            Spacer(minLength: 4)
                        }
                        Buttons(face: face)
                    } }
                    .liveDirection(english: !face.arabic)
                    .liveTypeCap()
                }
            } compactLeading: {
                LiveRenderStyleReader { NahjLiveCompactLeading(face: face) }
                    .accessibilityLabel(Text(verbatim: face.arabic ? "نهج" : "NAHJ"))
            } compactTrailing: {
                LiveRenderStyleReader { NahjLiveCompactTrailing(face: face) }.liveDirection(english: !face.arabic)
            } minimal: {
                LiveRenderStyleReader { NahjLiveMinimalView(face: face) }
            }
            .keylineTint(NahjLiveTheme.color(face.tone))
            .widgetURL(face.destination == "review" ? NahjLink.url("today") : NahjLink.url(face.destination))
        }
        .liveSmallFamily()
    }
}
#endif
