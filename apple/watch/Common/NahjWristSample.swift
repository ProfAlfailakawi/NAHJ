import Foundation

// MARK: - Sample readings for the gallery and for review on a simulator (never real data, never sent anywhere)

enum NahjWristSample {
    static func snapshot(_ name: String, at now: Date) -> WatchSnapshot? {
        let zone = TimeZone.current
        let rows = [NahjWaitingRow(kind: "money", risk: 3, askedAt: now.addingTimeInterval(-2 * 3600)),
                    NahjWaitingRow(kind: "external", risk: 2, askedAt: now.addingTimeInterval(-40 * 60)),
                    NahjWaitingRow(kind: "records", risk: 1, askedAt: now.addingTimeInterval(-5 * 3600)),
                    NahjWaitingRow(kind: "other", risk: 0, askedAt: now.addingTimeInterval(-10 * 60))]
        switch name {
        case "waiting": return nil
        case "signedout": return .signedOut(at: now, zone: zone)
        case "stale":
            let y = now.addingTimeInterval(-26 * 3600)
            return NahjWristBuilder.snapshot(NahjWristInput(role: .decider, waiting: rows), readAt: y, now: y, zone: zone)
        case "emergency":
            return NahjWristBuilder.snapshot(NahjWristInput(role: .decider, waiting: rows, emergencyOn: true, emergencySince: now.addingTimeInterval(-12 * 60),
                                                            skillsStopped: 5, escalated: 2), readAt: now, now: now, zone: zone)
        case "employee":
            return NahjWristBuilder.snapshot(NahjWristInput(role: .employee, request: .waiting, percent: 60), readAt: now, now: now, zone: zone)
        case "approved":
            return NahjWristBuilder.snapshot(NahjWristInput(role: .employee, request: .approved), readAt: now, now: now, zone: zone)
        case "viewer":
            return NahjWristBuilder.snapshot(NahjWristInput(role: .none), readAt: now, now: now, zone: zone)
        default:
            return NahjWristBuilder.snapshot(NahjWristInput(role: .decider, waiting: rows, escalated: 1), readAt: now, now: now, zone: zone)
        }
    }
}
