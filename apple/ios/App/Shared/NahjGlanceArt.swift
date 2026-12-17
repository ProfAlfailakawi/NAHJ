import SwiftUI

// MARK: - NAHJ's own drawing: institutional blue glass, and an approval as a seal that is still waiting
//
// Three marks, one per question: the seal hovering over its empty imprint (what waits for my decision), the route of
// stations (my work), and the governance ring (is the automation well). No logo. No WidgetKit, so tests can draw them.

/// The Home Screen's light or dark, and whether the system has taken the colours away (tinted, clear, StandBy at night).
struct NahjInk {
    var light: Bool
    var plain: Bool = false

    private func pick(_ l: (Double, Double, Double), _ d: (Double, Double, Double)) -> Color {
        let c = light ? l : d
        return Color(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255)
    }
    var ink: Color { plain ? .primary : pick((16, 33, 63), (240, 243, 252)) }
    var muted: Color { plain ? .secondary : pick((61, 79, 115), (178, 190, 222)) }
    var accent: Color { plain ? .primary : pick((47, 67, 168), (176, 189, 246)) }
    var brass: Color { plain ? .primary : pick((126, 84, 18), (236, 192, 126)) }
    var rose: Color { plain ? .primary : pick((140, 47, 38), (243, 167, 156)) }
    var onAccent: Color { pick((255, 255, 255), (16, 24, 48)) }
    var fieldTop: Color { pick((244, 247, 254), (28, 42, 84)) }
    var fieldBottom: Color { pick((210, 222, 246), (10, 16, 38)) }
    func risk(_ r: Int) -> Color { r >= 2 ? rose : brass }
}

/// The glass: a blue field and two panes leaning over it, each with its lit edge.
struct NahjGlass: View {
    let ink: NahjInk
    var body: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(colors: [ink.fieldTop, ink.fieldBottom], startPoint: .top, endPoint: .bottom)
                pane(g.size.width * 0.75, g.size.height * 1.5).offset(x: g.size.width * 0.34, y: -g.size.height * 0.18)
                pane(g.size.width * 0.5, g.size.height * 1.5).offset(x: g.size.width * 0.56, y: g.size.height * 0.12)
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
    private func pane(_ w: CGFloat, _ h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color.white.opacity(ink.light ? 0.28 : 0.05))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(ink.light ? 0.7 : 0.12), lineWidth: 1))
            .frame(width: w, height: h)
            .rotationEffect(.degrees(18))
    }
}

/// The stamp's notched rim.
struct NahjSealShape: Shape {
    var teeth = 20
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        for i in 0..<(teeth * 2) {
            let a = Double(i) / Double(teeth * 2) * 2 * .pi
            let q = i % 2 == 0 ? r : r * 0.9
            let point = CGPoint(x: c.x + q * cos(a), y: c.y + q * sin(a))
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }
}

/// Waiting: the seal hovers above the dashed place where it has not yet come down. Nothing waiting: it rests, with a tick.
struct NahjSeal: View {
    let count: Int
    let risk: Int
    let ink: NahjInk
    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height * 0.86)
            let tint = count == 0 ? ink.accent : ink.risk(risk)
            VStack(spacing: side * 0.02) {
                ZStack {
                    NahjSealShape().fill(tint.opacity(ink.plain ? 0.12 : 0.16))
                    NahjSealShape().stroke(tint, lineWidth: max(1.5, side * 0.022))
                    Circle().stroke(tint.opacity(0.7), lineWidth: 1).padding(side * 0.12)
                    if count >= 1 && risk >= 2 { Circle().stroke(tint, lineWidth: max(1.5, side * 0.02)).padding(side * 0.17) }
                    if count == 0 {
                        Image(systemName: "checkmark").font(.system(size: side * 0.34, weight: .bold)).foregroundStyle(tint)
                    } else {
                        Text(verbatim: count > 99 ? "99+" : "\(count)")
                            .font(.system(size: side * (count > 99 ? 0.24 : count > 9 ? 0.34 : 0.44), weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ink.ink).minimumScaleFactor(0.5).lineLimit(1)
                    }
                }
                .frame(width: side * 0.84, height: side * 0.84)
                .rotationEffect(.degrees(count == 0 ? 0 : -7))
                Ellipse().stroke(tint.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, dash: count == 0 ? [] : [3, 3]))
                    .frame(width: side * 0.64, height: side * 0.1)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .widgetTintable()
        .accessibilityHidden(true)
    }
}

/// My work as stations on a line: the big one is next, the small ones follow it.
struct NahjRoute: View {
    let count: Int
    let urgent: Bool
    let rightToLeft: Bool
    let ink: NahjInk
    var body: some View {
        Canvas { c, size in
            let beads = min(max(count, 0), 6)
            let step = (size.width - 22) / CGFloat(6)
            func point(_ i: Int) -> CGPoint {
                let x = 11 + step * CGFloat(i)
                return CGPoint(x: rightToLeft ? size.width - x : x, y: size.height / 2 + CGFloat(sin(Double(i) * 1.1)) * size.height * 0.22)
            }
            var line = Path()
            line.move(to: point(0))
            for i in 1...6 { line.addLine(to: point(i)) }
            c.stroke(line, with: .color(ink.accent.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: beads == 0 ? [3, 4] : []))
            let tint = urgent ? ink.rose : ink.accent
            for i in 0..<beads {
                let r: CGFloat = i == 0 ? 8 : 3.5, p = point(i)
                let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                c.fill(dot, with: .color(i == 0 ? tint : ink.accent.opacity(0.85)))
                if i == 0 { c.stroke(Path(ellipseIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)), with: .color(tint), lineWidth: 1.5) }
            }
        }
        .widgetTintable()
        .accessibilityHidden(true)
    }
}

/// The governance ring: a lit arc for every running skill, a hollow one for every stopped one; an emergency stop bars it.
struct NahjGovernanceRing: View {
    let health: NahjGlanceHealth
    let ink: NahjInk
    var body: some View {
        Canvas { c, size in
            let r = min(size.width, size.height) / 2 - 5
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let total = health.running + health.stopped
            let shown = min(max(total, 1), 14)
            let stopped = total == 0 ? 0 : min(shown, max(health.stopped > 0 ? 1 : 0, Int((Double(health.stopped) / Double(total) * Double(shown)).rounded())))
            let span = 360.0 / Double(shown), gap = shown == 1 ? 0.0 : min(14, span * 0.3)
            for i in 0..<shown {
                var arc = Path()
                arc.addArc(center: centre, radius: r, startAngle: .degrees(-90 + span * Double(i) + gap / 2),
                           endAngle: .degrees(-90 + span * Double(i + 1) - gap / 2), clockwise: false)
                if health.paused { c.stroke(arc, with: .color(ink.rose), style: StrokeStyle(lineWidth: 6)) }
                else if total == 0 { c.stroke(arc, with: .color(ink.muted), style: StrokeStyle(lineWidth: 2, dash: [3, 4])) }
                else if i >= shown - stopped { c.stroke(arc, with: .color(ink.brass), style: StrokeStyle(lineWidth: 2, dash: [2, 3])) }
                else { c.stroke(arc, with: .color(ink.accent), style: StrokeStyle(lineWidth: 6)) }
            }
        }
        .overlay {
            GeometryReader { g in
                let side = min(g.size.width, g.size.height)
                Image(systemName: health.paused ? "pause.fill" : health.stopped > 0 ? "exclamationmark" : health.running > 0 ? "checkmark" : "minus")
                    .font(.system(size: side * 0.32, weight: .bold))
                    .foregroundStyle(health.paused ? ink.rose : health.stopped > 0 ? ink.brass : ink.accent)
                    .frame(width: g.size.width, height: g.size.height)
            }
        }
        .widgetTintable()
        .accessibilityHidden(true)
    }
}

#if canImport(WidgetKit)
import WidgetKit
#endif

private extension View {
    /// Tinted and clear Home Screens colour the drawings with the accent.
    @ViewBuilder func widgetTintable() -> some View {
        #if canImport(WidgetKit)
        if #available(iOS 16.0, macOS 13.0, *) { self.widgetAccentable() } else { self }
        #else
        self
        #endif
    }
}
