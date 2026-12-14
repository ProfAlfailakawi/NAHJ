import Foundation
import WatchKit

// MARK: - The one thing that taps: the two calls of section 6.9
//
// «نداء» when the emergency stop goes on, and when escalated tasks rise (`NahjWristCues`). Every tap goes through the kit's
// single function (`WatchKitHaptic.fire`), which keeps the once-per-event ledger and the quiet hours. It runs when a reading
// arrives: while the app is on screen, and when the system wakes the app for a complication transfer. Nothing taps on a
// schedule of its own, and a periodic refresh never taps.

@MainActor
final class NahjWristHaptics {
    static let shared = NahjWristHaptics()
    private static let seenKey = "nahj.wrist.seen"

    /// Quiet hours: the kit's default (22:00 to 07:00 on the reading's own clock) until the owner sets NAHJ's (section 9, item 6).
    static var quietHours: WatchQuietHours { .chosen() }

    private var seen: NahjWristSeen? {
        get { UserDefaults.standard.data(forKey: Self.seenKey).flatMap { try? JSONDecoder().decode(NahjWristSeen.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: Self.seenKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.seenKey) }
        }
    }

    /// Looks at the newest reading once; taps at most once.
    func check(now: Date = Date()) {
        let snapshot = WatchVault.read()
        let r = NahjWristCues.evaluate(snapshot, seen: seen, at: now)
        seen = r.seen
        let zone = snapshot?.timeZone ?? .current
        for cue in r.candidates {
            let verdict = WatchKitHaptic.fire(cue.kind, eventID: cue.id, at: now, zone: zone, quiet: Self.quietHours)
            if verdict == .play || verdict == .quiet { break }
        }
    }
}
