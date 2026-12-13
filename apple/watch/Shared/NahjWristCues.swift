import Foundation

// MARK: - When the wrist taps (pure rules; the tap itself is the kit's `WatchKitHaptic.play`)
//
// Section 6.9 names two moments and no others, both «نداء» (call), both for the people who decide:
//   • the emergency stop goes on: once per stop (the stop's own start time names it);
//   • escalated tasks rise: once when the count goes up within the same day (a count that falls, or comes back to a number it
//     already reached that week, is silent: the kit's ledger keeps each id for seven days).
// Only a fresh reading taps (read within the last quarter hour): an old fact arriving late is news to no one. At most one tap
// per reading: the emergency stop first. Employees get no tap (6.9 names none for them). Quiet hours are the kit's.

struct NahjWristCue: Equatable {
    let id: String
    let kind: WatchHapticKind
}

/// What the watch last saw, kept between readings so a rise can be told from a repeat.
struct NahjWristSeen: Codable, Equatable {
    var escalated: Int
    /// The reading's day (yyyy-MM-dd on its own clock): a new day starts from what that day's first reading says.
    var day: String
}

enum NahjWristCues {
    /// A reading older than this taps nothing.
    static let freshFor: TimeInterval = 15 * 60

    /// The taps a new reading may make, the emergency stop first, and what to remember for the next reading. The caller plays
    /// the first one the kit lets through (`WatchKitHaptic.fire` says `.play`) and no other: one tap per reading at most. A stop
    /// that already tapped is `.alreadyPlayed` there, so a rise of escalated tasks during a long stop still taps once.
    static func evaluate(_ s: WatchSnapshot?, seen: NahjWristSeen?, at now: Date) -> (candidates: [NahjWristCue], seen: NahjWristSeen?) {
        guard let s else { return ([], seen) }
        // Signed out or another person: start again from nothing.
        guard s.status == .signedIn else { return ([], nil) }
        let f = NahjWrist.facts(of: s)
        guard f.role == .decider else { return ([], nil) }
        // An old reading neither taps nor moves the memory: the next fresh one is compared with what was really seen.
        guard NahjWrist.isTrusted(s, at: now) else { return ([], seen) }
        let day = s.dayKey(s.readAt)
        let next = NahjWristSeen(escalated: f.escalated, day: day)
        guard now.timeIntervalSince(s.readAt) <= freshFor else { return ([], next) }
        var out: [NahjWristCue] = []
        if f.emergencyOn, f.emergencySince > 0 {
            out.append(NahjWristCue(id: "nahj.emergency.\(f.emergencySince)", kind: .call))
        }
        if let seen, seen.day == day, f.escalated > seen.escalated {
            out.append(NahjWristCue(id: "nahj.escalated.\(day).\(f.escalated)", kind: .call))
        }
        return (out, next)
    }
}
