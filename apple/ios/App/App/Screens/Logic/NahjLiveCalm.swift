import Foundation

// The calm charter for NAHJ's one Live Activity (apple/LiveActivityKit/CALM.md): the kit's engine, hide memory, alert policy and
// counters, bound to NAHJ's moments (section 6.9). Pure Foundation + the kit's Calm files, so the tests run the code that ships.
// server/liveMoments.ts holds the same order and the same sound verdict; `nahj-live-moments-contract.json` is written from the
// server and read by this app's tests, so the two cannot drift apart.

/// One moment as the server describes it (`GET /api/push/live-moments`), or as the app builds it from what its own screen holds.
struct NahjLiveMoment: Equatable {
    var kind: NahjMoment
    /// Changes with the event: a hidden moment stays hidden, a NEW one (another emergency stop, a newer request) shows.
    var eventKey: String
    var isFinal: Bool
    var finalAt: Date?
    var state: NahjLiveState
}

enum NahjLiveCalm {
    /// The kinds this app registers for the counters (`LiveMetrics.record(allowed:)`): static labels, never an id or a name.
    static let metricKinds: Set<String> = Set(NahjMoment.allCases.map(\.metricKind))

    /// Who decides (server/liveMoments.ts): the role that receives approvals, the emergency stop and the queues. An unknown role
    /// (not read yet) is treated as one, so no choice is missing.
    static func decides(role: String?) -> Bool { role.map { ["admin", "owner", "manager"].contains($0) } ?? true }
    /// The roles that can receive any card at all.
    static func hasCards(role: String?) -> Bool { decides(role: role) || role == "operator" }
    /// The kinds the «شاشة القفل» page lists for a role. The emergency stop is not one: it has no switch of its own.
    static func pageKinds(role: String?) -> [NahjMoment] {
        if decides(role: role) { return NahjMoment.allCases.filter(\.offable) }
        return role == "operator" ? [.request, .teaching] : []
    }

    /// The page's state. The main switch is off when the person turned it off, never said yes, or (a role without the emergency
    /// stop) turned every one of its kinds off.
    static func screenSettings(_ stored: LiveCalmSettings, allowed: Bool, role: String?) -> LiveCalmSettings {
        var s = stored
        let none = !decides(role: role) && pageKinds(role: role).allSatisfy { stored.disabledCards.contains($0.metricKind) }
        s.allOff = stored.allOff || !allowed || none
        return s
    }

    /// A change made on the page, as what is stored: the main switch going on with every kind of the role off brings them back.
    static func storing(_ edited: LiveCalmSettings, shown: LiveCalmSettings, role: String?) -> LiveCalmSettings {
        var s = edited
        let kinds = pageKinds(role: role)
        if shown.allOff, !edited.allOff, kinds.allSatisfy({ edited.disabledCards.contains($0.metricKind) }) {
            for m in kinds { s.setCard(m.metricKind, on: true) }
        }
        return s
    }

    /// A moment as a candidate of the engine.
    static func candidate(_ m: NahjLiveMoment) -> LiveCandidate {
        LiveCandidate(key: m.kind.rawValue, kind: m.kind.metricKind,
                      priority: LivePriorityClass(rawValue: m.kind.cls) ?? .followOnly, endsAt: nil, rank: m.kind.rank, tiebreak: m.eventKey, eventKey: m.eventKey)
    }

    struct Picked: Equatable {
        var primary: NahjLiveMoment?
        var others: Int
    }

    /// Exactly one primary among the moments, minus what the person hid or switched off; the rest is the chip. `allowing` is any
    /// extra filter (a card swiped away before this release stays away until a newer request).
    static func pick(_ moments: [NahjLiveMoment], hide: LiveHideMemory, settings: LiveCalmSettings, allowing: (NahjLiveMoment) -> Bool = { _ in true }) -> Picked {
        let usable = moments.filter(allowing)
        // The emergency stop is never filtered out by a «stop» or a switch (it can only be muted), whatever an old memory says.
        var hide = hide, settings = settings
        hide.stopped.remove(NahjMoment.emergency.metricKind)
        settings.disabledCards.remove(NahjMoment.emergency.metricKind)
        let pick = LivePriorityEngine.pick(usable.map(candidate), hide: hide, settings: settings)
        guard let key = pick.primary else { return Picked(primary: nil, others: 0) }
        let primary = usable.first { $0.kind.rawValue == key.key && $0.eventKey == key.eventKey }
        return Picked(primary: primary, others: pick.othersCount)
    }

    /// The state the card shows: the moment's own, with the number of the others behind it.
    static func shown(_ picked: Picked) -> NahjLiveState? {
        guard var state = picked.primary?.state else { return nil }
        state.others = picked.others > 0 ? min(picked.others, 99) : nil
        return state
    }

    // MARK: Sound

    /// Rule 3: one sound, at a decisive moment only.
    static func verdict(kind: NahjMoment, settings: LiveCalmSettings, now: Date, calendar: Calendar = .current) -> LiveAlertVerdict {
        LiveAlertPolicy.verdict(decisive: kind.decisive, kindAlertsOn: settings.alertsAllowed(kind: kind.metricKind),
                                quiet: settings.quiet, now: now, calendar: calendar)
    }

    /// What the registration sends so the SERVER keeps the same silence and the same memory: this app understands moments
    /// (`cap` 2), the muted decisive kinds, the quiet window as «startMinute-endMinute», the phone's UTC offset in seconds, and
    /// what the person hid (up to eight event keys, newest first), so the server does not show or start them again.
    static func serverFields(settings: LiveCalmSettings, hide: LiveHideMemory, tz: TimeZone = .current, now: Date = Date()) -> [String: String] {
        var out = ["cap": "2", "tz": String(tz.secondsFromGMT(for: now))]
        let off = offKinds(settings: settings, hide: hide)
        if !off.isEmpty { out["off"] = off.joined(separator: ",") }
        let muted = NahjMoment.allCases.filter { $0.decisive && settings.mutedAlerts.contains($0.metricKind) }.map(\.rawValue).sorted()
        if !muted.isEmpty { out["mute"] = muted.joined(separator: ",") }
        if settings.quiet.enabled { out["quiet"] = "\(settings.quiet.startMinute)-\(settings.quiet.endMinute)" }
        let handled = hide.hiddenEvents.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(8)
            .compactMap { $0.key.components(separatedBy: "\u{1F}").last }.filter { !$0.isEmpty && !$0.contains(",") }
        if !handled.isEmpty { out["follows"] = handled.joined(separator: ",") }
        return out
    }

    /// «start-end» in minutes since midnight, the format the registration sends and the server reads.
    static func quiet(_ text: String) -> LiveQuietHours? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, parts.allSatisfy({ (0...1439).contains($0) }) else { return nil }
        return LiveQuietHours(enabled: true, startMinute: parts[0], endMinute: parts[1])
    }

    /// The kinds the person stopped (the third-hide question) or switched off on the cards page: the server neither shows nor starts
    /// them. The emergency stop is never in the list.
    static func offKinds(settings: LiveCalmSettings, hide: LiveHideMemory) -> [String] {
        NahjMoment.allCases.filter { $0.offable && (settings.disabledCards.contains($0.metricKind) || hide.stopped.contains($0.metricKind)) }.map(\.rawValue).sorted()
    }

    /// The «stop» answer: the card switch goes off (one place the person can turn it back on), and the question counts as asked.
    static func applyStop(_ kind: NahjMoment, stop: Bool, settings: LiveCalmSettings, hide: LiveHideMemory) -> (LiveCalmSettings, LiveHideMemory) {
        var s = settings, h = hide
        h.answerStop(kind: kind.metricKind, stop: false)
        if stop, kind.offable { s.setCard(kind.metricKind, on: false) }
        return (s, h)
    }

    /// The cards page turning a kind back on also clears an old «stopped» mark, so nothing stays off behind the person's back.
    static func resume(_ kind: NahjMoment, settings: LiveCalmSettings, hide: LiveHideMemory) -> (LiveCalmSettings, LiveHideMemory) {
        var s = settings, h = hide
        s.setCard(kind.metricKind, on: true)
        h.resume(kind: kind.metricKind)
        return (s, h)
    }

    /// The only `UserDefaults` keys that prove a phone ran the first release: written after a registration, a card or a swipe.
    /// NOT `nahj.live.startToken` (the system's token, stored at every launch before sign-in) and not the outbox.
    static let firstReleaseKeys: Set<String> = ["nahj.live.device", "nahj.live.tokens", "nahj.live.dismissedAt"]
    static func hadFirstRelease(keys: some Collection<String>) -> Bool { keys.contains { firstReleaseKeys.contains($0) } }

    /// The moments the screen holds beat the server's list only while the screen's reading is newer than the list: a decided
    /// request must not come back from a minute-old answer. The approvals moment is replaced (or removed) by the screen's.
    static func merge(server: [NahjLiveMoment]?, local: NahjLiveMoment?, localIsNewer: Bool) -> [NahjLiveMoment] {
        guard let server else { return local.map { [$0] } ?? [] }
        guard localIsNewer else { return server }
        return server.filter { $0.kind != .approvals } + (local.map { [$0] } ?? [])
    }

    // MARK: Permission (rule 8)

    /// The first moment that deserves the question: a decisive card is about to be shown. Never at launch, never twice.
    static func worthyEvent(_ picked: Picked) -> Bool { picked.primary.map { $0.kind.decisive && !$0.isFinal } ?? false }

    /// The state of the question. An answer wins; then a phone that already ran the first release counts as allowed (an update
    /// never takes its card away). Only a fresh install is asked.
    static func permissionStatus(answeredYes: Bool?, hadFirstRelease: Bool) -> LivePermissionStatus {
        if let yes = answeredYes { return yes ? .allowed : .denied }
        return hadFirstRelease ? .allowed : .notDetermined
    }

    /// «Asked» is written only when the question really reached the screen; otherwise it is still waiting for the next worthy look.
    static func recordingAsked(_ state: LivePermissionState, shown: Bool, now: Date) -> LivePermissionState {
        var next = state
        if shown { next.recordAsked(now: now) }
        return next
    }

    // MARK: Fallback (rules 10 and 11)

    /// What a person who switched cards off (or whose phone cannot show one) gets for a decisive moment: nothing, or one ordinary
    /// notification, silent in quiet hours. NAHJ already sends the ordinary notification for these events (server/notify.ts), so this
    /// decision is tested but nothing new is scheduled by the app.
    static func fallback(kind: NahjMoment, cardVisible: Bool, alreadyNotified: Bool, settings: LiveCalmSettings, now: Date, calendar: Calendar = .current) -> LiveDelivery {
        settings.fallback.delivery(cardVisible: cardVisible, alreadyNotified: alreadyNotified, verdict: verdict(kind: kind, settings: settings, now: now, calendar: calendar))
    }

    // MARK: Reading the server

    private struct Wire: Decodable {
        struct Row: Decodable { var kind: String; var eventKey: String; var final: Bool?; var finalAt: Double?; var state: NahjLiveState }
        var moments: [Row]
    }

    /// The server's list. A kind the app does not know (a newer server) is skipped, never guessed. nil: not readable at all.
    static func decode(_ data: Data) -> [NahjLiveMoment]? {
        guard let wire = try? JSONDecoder().decode(Wire.self, from: data) else { return nil }
        return wire.moments.compactMap { row in
            guard let kind = NahjMoment(rawValue: row.kind), !row.eventKey.isEmpty else { return nil }
            var state = row.state
            state.moment = kind.rawValue
            return NahjLiveMoment(kind: kind, eventKey: row.eventKey, isFinal: row.final == true, finalAt: row.finalAt.map { Date(timeIntervalSince1970: $0 / 1000) }, state: state)
        }
    }

    /// Offline, or a server that does not know moments yet: the approvals moment from the person's own screen, as before.
    static func approvalsMoment(_ state: NahjLiveState?, newest: Date?) -> NahjLiveMoment? {
        guard var state, state.pending > 0 else { return nil }
        state.moment = NahjMoment.approvals.rawValue
        state.n = state.pending
        let ms = newest.map { Int(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0
        return NahjLiveMoment(kind: .approvals, eventKey: "approvals:\(ms)", isFinal: false, finalAt: nil, state: state)
    }

    /// The relevance the system uses to order cards: the same table as the server's.
    static func relevance(_ state: NahjLiveState) -> Double {
        switch NahjMoment(rawValue: state.moment ?? "approvals") ?? .approvals {
        case .emergency: return 100
        case .approvals: return Double(state.risk * 25 + 25)
        case .escalated: return 60
        case .connector: return 55
        case .request: return 45
        case .training, .teaching: return 30
        }
    }
}
