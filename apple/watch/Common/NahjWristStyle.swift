import SwiftUI

// MARK: - نهج's identity on the watch
//
// DESIGN.md's night tokens, no new values: the ground is the iPhone widgets' own field (`NahjPalette`: accent #2f6b55 to
// deep #13201c); the touch of colour is `--moss-text` (#86cdb0); the hero number is `--ink` (#ece8dc); the card is
// `--ink-bg` (#24493d); amber and rose are `--amber-ink` (#ecc07e) and `--rose-ink` (#f3a79c), as on the Lock Screen card.

enum NahjWristStyle {
    static let moss = Color(red: 134 / 255, green: 205 / 255, blue: 176 / 255)
    static let ink = Color(red: 236 / 255, green: 232 / 255, blue: 220 / 255)
    static let inkBG = Color(red: 36 / 255, green: 73 / 255, blue: 61 / 255)
    static let mossNight = Color(red: 63 / 255, green: 154 / 255, blue: 125 / 255)
    static let amber = Color(red: 236 / 255, green: 192 / 255, blue: 126 / 255)
    static let rose = Color(red: 243 / 255, green: 167 / 255, blue: 156 / 255)
    static let accent = Color(red: 47 / 255, green: 107 / 255, blue: 85 / 255)
    static let deep = Color(red: 19 / 255, green: 32 / 255, blue: 28 / 255)

    static var field: LinearGradient {
        LinearGradient(colors: [accent, deep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static let waitingSymbol = "tray.full"
    static let emergencySymbol = "pause.octagon"
    static let escalatedSymbol = "arrow.up.circle"
    static let taskSymbol = "checklist"

    /// The risk's colour: amber for high, rose for critical, as on the Lock Screen card; the plain ink otherwise.
    static func color(risk: Int) -> Color { risk >= 3 ? rose : (risk == 2 ? amber : ink) }

    static func symbol(for day: WatchDay) -> String {
        switch day {
        case .waiting: return "iphone"
        case .signedOut: return "person.crop.circle.badge.exclamationmark"
        case .stale, .partial: return "clock.arrow.circlepath"
        case .weekend, .empty, .finished: return "checkmark.circle"
        case .focus: return waitingSymbol
        }
    }

    static let theme = WatchKitTheme(accent: moss, highlight: ink, card: inkBG.opacity(0.85), comfortable: mossNight, near: amber, late: rose)
}

/// The widget kinds, shared by the app (which reloads them) and the widget extension (which draws them).
enum NahjWristKinds {
    static let face = "NahjWatchFace"
    static let stack = "NahjWatchStack"
}
