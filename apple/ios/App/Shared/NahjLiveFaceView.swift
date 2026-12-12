#if canImport(SwiftUI)
import SwiftUI

// Draws a `NahjLiveFace` (NahjLiveFace.swift) on every surface. SwiftUI only: no ActivityKit, no WidgetKit, so the gallery renders
// the very same views on the Mac. The widget puts them inside its ActivityConfiguration regions and adds its own background,
// buttons and links. Colours are the app's own (`NahjPalette`, DESIGN.md's green, amber and rose); the symbols are SF Symbols.
// No image, so no logo can enter the card.

enum NahjLiveSurface: Equatable { case lockScreen, expanded, alwaysOn, small, stand }

enum NahjLiveTheme {
    static func color(_ tone: NahjLiveFace.Tone) -> Color {
        switch tone {
        case .calm, .done: return NahjPalette.tint
        case .attention: return NahjPalette.amber
        case .urgent: return NahjPalette.rose
        case .muted: return Color.white.opacity(0.6)
        }
    }
    /// Phase 10 (tinted and clear, best effort): in the system's accented or vibrant look no saturated fill is drawn, so the tone colour
    /// becomes the plain text colour. The state is still said by its word and its symbol, never by colour alone.
    static func color(_ tone: NahjLiveFace.Tone, style: LiveRenderStyle) -> Color { style.color(color(tone)) }
    static func dim(_ color: Color, _ reduced: Bool) -> Color { reduced ? color.opacity(0.65) : color }
    static func latin(_ arabic: Bool) -> Locale { Locale(identifier: arabic ? "ar_KW@numbers=latn" : "en_US_POSIX") }
}

/// A clock the system runs by itself (`Text(since, style: .timer)`), left to right with Latin digits. In the gallery (`now` given) it is
/// a fixed text, so the picture is stable. A clock is only drawn for a start in the past: never `0:00` and never a negative one.
struct NahjLiveClockText: View {
    let since: Date
    let now: Date?
    var body: some View {
        if let now {
            Text(verbatim: LiveCountdown.clock(now.timeIntervalSince(since)) ?? "—").monospacedDigit()
        } else if since <= Date() {
            Text(since, style: .timer).monospacedDigit()
                .environment(\.locale, Locale(identifier: "en_US")).environment(\.layoutDirection, .leftToRight)
        }
    }
}

/// The hero: a count, a running clock or a status word. One per card.
struct NahjLiveHero: View {
    let face: NahjLiveFace
    let now: Date?
    var size: CGFloat = 34
    var reduced = false
    var body: some View {
        let color = NahjLiveTheme.dim(face.tone == .muted ? .white : .white, reduced)
        Group {
            switch face.hero {
            case let .number(text): Text(verbatim: text).monospacedDigit().contentTransition(.numericText())
            case let .timer(since): NahjLiveClockText(since: since, now: now)
            case let .word(text): Text(verbatim: text).font(.system(size: size * 0.72, weight: .bold, design: .rounded))
            }
        }
        .font(.system(size: size, weight: .heavy, design: .rounded))
        .foregroundStyle(face.old ? color.opacity(0.6) : color)
        .lineLimit(1).minimumScaleFactor(0.5)
    }
}

struct NahjLiveChipView: View {
    let text: String
    var color: Color = NahjPalette.tint
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        Text(verbatim: text).font(.system(.caption2, design: .rounded).weight(.bold)).foregroundStyle(style.isFullColor ? NahjPalette.deep : Color.primary)
            .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(style.isFullColor ? color : Color.primary.opacity(0.22))).monospacedDigit()
    }
}

/// The word that carries a state beside its colour («خطورة عالية», «عاجل»), with a symbol, so colour is never the only carrier.
struct NahjLiveStatePill: View {
    let text: String
    let symbol: String
    let tone: NahjLiveFace.Tone
    var reduced = false
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        let color = NahjLiveTheme.color(tone, style: style)
        // Full colour keeps the saturated fill with dark text; tinted and clear draw an outline-weight fill with plain text.
        let solid = !reduced && style.isFullColor
        Label(text, systemImage: symbol).font(.caption.weight(.semibold))
            .foregroundStyle(solid ? NahjPalette.deep : color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(solid ? color : color.opacity(0.2)))
            .lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// One card on the Lock Screen, the expanded island, the Always-On display, the Smart Stack and the stand. `accessory` is the
/// widget's real buttons (or the gallery's look-alikes).
struct NahjLiveFaceView<Accessory: View>: View {
    let face: NahjLiveFace
    let surface: NahjLiveSurface
    var now: Date? = nil
    @ViewBuilder var accessory: () -> Accessory
    @Environment(\.liveRenderStyle) private var style

    var body: some View {
        let reduced = surface == .alwaysOn
        Group {
            switch surface {
            case .small: small(reduced)
            case .stand: stand
            default: full(reduced)
            }
        }
        .environment(\.layoutDirection, face.arabic ? .rightToLeft : .leftToRight)
        .environment(\.locale, NahjLiveTheme.latin(face.arabic))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: face.spoken()))
    }

    private func full(_ reduced: Bool) -> some View {
        let tint = NahjLiveTheme.dim(NahjLiveTheme.color(face.tone, style: style), reduced)
        let text = NahjLiveTheme.dim(.white, reduced)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: face.symbol).font(.subheadline).foregroundStyle(tint).accessibilityHidden(true)
                Text(verbatim: face.title).font(.system(.subheadline, design: .rounded).weight(.heavy)).foregroundStyle(text)
                    .lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                Spacer(minLength: 6)
                if let chip = face.chip { NahjLiveChipView(text: chip, color: tint) }
                if !reduced, let season = NahjLiveBeauty.season(for: face, now: now ?? Date()) { NahjLiveSeasonMark(visual: season) }
                Text(verbatim: face.arabic ? "نهج" : "NAHJ").font(.system(.caption2, design: .rounded).weight(.heavy)).foregroundStyle(.white.opacity(0.7))
            }
            // Hero and its small words on the left, the state word and the general kind on the right: one row, so the card stays
            // inside the banner (120 points in the gallery, 160 at most on the system).
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let caption = face.caption {
                            Text(verbatim: caption).font(.caption).foregroundStyle(text.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        NahjLiveHero(face: face, now: now, size: 30, reduced: reduced)
                    }
                    if let foot = face.foot {
                        HStack(spacing: 5) {
                            Text(verbatim: foot)
                            if let timer = face.footTimer { NahjLiveClockText(since: timer, now: now) }
                        }
                        .font(.caption).foregroundStyle(text.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 3) {
                    if let state = face.stateWord, !face.old {
                        NahjLiveStatePill(text: state, symbol: face.symbol, tone: face.tone, reduced: reduced)
                    }
                    if let flag = face.flag { Text(verbatim: flag).font(.caption.weight(.semibold)).foregroundStyle(text.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.7).privacySensitive() }
                }
            }
            accessory()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func small(_ reduced: Bool) -> some View {
        let tint = NahjLiveTheme.dim(NahjLiveTheme.color(face.tone, style: style), reduced)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: face.symbol).foregroundStyle(tint).accessibilityHidden(true)
                Text(verbatim: face.title).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
            }
            NahjLiveHero(face: face, now: now, size: 22, reduced: reduced)
            if let chip = face.chip { NahjLiveChipView(text: chip, color: tint) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(8)
    }

    private var stand: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: face.symbol).font(.system(size: 44)).foregroundStyle(NahjLiveTheme.color(face.tone, style: style))
                Text(verbatim: face.title).font(.system(size: 40, weight: .semibold)).foregroundStyle(.white)
            }
            NahjLiveHero(face: face, now: now, size: 120)
            if let caption = face.caption { Text(verbatim: caption).font(.system(size: 28)).foregroundStyle(.white.opacity(0.8)) }
            HStack(spacing: 12) {
                if let state = face.stateWord, !face.old { NahjLiveStatePill(text: state, symbol: face.symbol, tone: face.tone) }
                if let flag = face.flag { Text(verbatim: flag).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white.opacity(0.9)) }
                if let chip = face.chip { NahjLiveChipView(text: chip, color: NahjLiveTheme.color(face.tone, style: style)) }
                if let season = NahjLiveBeauty.season(for: face, now: now ?? Date()) { NahjLiveSeasonMark(visual: season, size: 24) }
            }
            if let foot = face.foot {
                HStack(spacing: 8) {
                    Text(verbatim: foot)
                    if let timer = face.footTimer { NahjLiveClockText(since: timer, now: now) }
                }
                .font(.system(size: 24)).foregroundStyle(.white.opacity(0.75))
            }
            accessory()
        }
        .padding(24)
    }
}

/// The one small symbol a season adds (Ramadan: a moon). It sits beside the wordmark, never replaces the card's own symbol, and is
/// drawn in the kit's dark-surface colour because the card's field is always NAHJ's deep green.
struct NahjLiveSeasonMark: View {
    let visual: LiveSeasonVisual
    var size: CGFloat = 12
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        Image(systemName: visual.symbol).font(.system(size: size, weight: .semibold))
            .foregroundStyle(style.isFullColor ? visual.dark.color : Color.primary).accessibilityHidden(true)
    }
}

extension NahjLiveFaceView where Accessory == EmptyView {
    init(face: NahjLiveFace, surface: NahjLiveSurface, now: Date? = nil) { self.init(face: face, surface: surface, now: now) { EmptyView() } }
}

// MARK: - The island's own regions (ActivityKit supplies them separately)

struct NahjLiveCompactLeading: View {
    let face: NahjLiveFace
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        Image(systemName: face.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(NahjLiveTheme.color(face.tone, style: style)).accessibilityHidden(true)
    }
}

/// One value or one glyph, no words.
struct NahjLiveCompactTrailing: View {
    let face: NahjLiveFace
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        Group {
            switch face.compact {
            case let .text(text): Text(verbatim: text).monospacedDigit()
            case let .glyph(name): Image(systemName: name)
            }
        }
        .font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(NahjLiveTheme.color(face.tone, style: style))
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 52)
        .environment(\.locale, NahjLiveTheme.latin(face.arabic))
    }
}

struct NahjLiveMinimalView: View {
    let face: NahjLiveFace
    @Environment(\.liveRenderStyle) private var style
    var body: some View {
        Image(systemName: face.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(NahjLiveTheme.color(face.tone, style: style)).accessibilityHidden(true)
    }
}
#endif
