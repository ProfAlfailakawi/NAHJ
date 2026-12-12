import XCTest
@testable import NahjLogic

/// Phase 9: NAHJ's one card and its moments (apple/LIVE_ACTIVITY.md, section «اللحظات»). The order table, the decisive list, the sound
/// verdicts and the lingers are read from `nahj-live-moments-contract.json`, which server/liveMoments.test.ts writes from the
/// server's own code and compares on every run: the two sides cannot drift apart. The mandatory scenarios are named in the tests.
final class NahjLiveMomentsTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 818_760_000)

    private struct Contract: Decodable {
        struct Order: Decodable { var cls: Int; var rank: Int }
        struct Verdict: Decodable { var kind: String; var tz: Int; var quiet: String; var mute: [String]; var at: Double; var verdict: String }
        struct Picked: Decodable { var primary: String; var others: [String] }
        var now: Double
        var order: [String: Order]
        var decisive: [String]
        var picked: Picked
        var verdicts: [Verdict]
        var lingerSeconds: [String: Double]
        var states: [String: NahjLiveState]
    }
    private func contract() throws -> Contract {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("nahj-live-moments-contract.json")
        return try JSONDecoder().decode(Contract.self, from: Data(contentsOf: url))
    }

    private func state(_ m: NahjMoment, n: Int = 2, since: Date? = nil, stage: String? = nil, arabic: Bool = true, pending: Int = 2, risk: Int = 0) -> NahjLiveState {
        NahjLiveState(pending: pending, since: since, risk: risk, arabic: arabic, kind: nil, top: nil, moment: m.rawValue, n: n, others: nil, stage: stage)
    }
    private func moment(_ m: NahjMoment, key: String? = nil, final: Bool = false, since: Date? = nil, stage: String? = nil) -> NahjLiveMoment {
        NahjLiveMoment(kind: m, eventKey: key ?? "\(m.rawValue):1", isFinal: final, finalAt: nil, state: state(m, since: since, stage: stage))
    }
    private func memory(_ suite: String) -> LiveCalmStore {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return LiveCalmStore(prefix: "t", defaults: defaults)
    }

    // MARK: The table is the server's

    func testOrderDecisiveAndPickMatchTheServer() throws {
        let c = try contract()
        for m in NahjMoment.allCases {
            XCTAssertEqual(m.cls, c.order[m.rawValue]?.cls, m.rawValue)
            XCTAssertEqual(m.rank, c.order[m.rawValue]?.rank, m.rawValue)
        }
        XCTAssertEqual(Set(NahjMoment.allCases.filter(\.decisive).map(\.rawValue)), Set(c.decisive))
        XCTAssertEqual(Int(NahjLiveRules.emergencyLinger), Int(c.lingerSeconds["emergency"] ?? 0))
        XCTAssertEqual(Int(NahjLiveRules.resultLinger), Int(c.lingerSeconds["request"] ?? 0))
        // The same moments the server picked from, at once: the same primary and the same others as the server picks.
        let all = NahjMoment.allCases.filter { c.states[$0.rawValue] != nil }.map { moment($0) }
        XCTAssertEqual(all.count, 1 + c.picked.others.count)
        let picked = NahjLiveCalm.pick(all, hide: LiveHideMemory(), settings: LiveCalmSettings())
        XCTAssertEqual(picked.primary?.kind.rawValue, c.picked.primary)
        XCTAssertEqual(picked.others, c.picked.others.count)
    }

    func testSoundVerdictsMatchTheServer() throws {
        let c = try contract()
        for v in c.verdicts {
            var settings = LiveCalmSettings()
            for k in v.mute { settings.setAlerts(NahjMoment(rawValue: k)!.metricKind, on: false) }
            if let q = NahjLiveCalm.quiet(v.quiet) { settings.quiet = q }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(secondsFromGMT: v.tz)!
            let got = NahjLiveCalm.verdict(kind: NahjMoment(rawValue: v.kind)!, settings: settings, now: Date(timeIntervalSince1970: v.at), calendar: cal)
            let word: String
            switch got {
            case .alert: word = "alert"
            case .silent(.notDecisive): word = "notDecisive"
            case .silent(.kindMuted): word = "kindMuted"
            case .silent(.quietHours): word = "quietHours"
            case .silent: word = "other"
            }
            XCTAssertEqual(word, v.verdict, "\(v.kind) quiet \(v.quiet) tz \(v.tz)")
        }
    }

    func testTheServersStatesDecodeAndDrawAFace() throws {
        let c = try contract()
        for (name, s) in c.states {
            let f = NahjLiveFace.make(state: s, now: now)
            XCTAssertEqual(f.moment.rawValue, name)
            XCTAssertFalse(f.title.isEmpty)
            XCTAssertFalse(f.isFinal)
        }
        // An older server's state has none of the new fields: it is the approvals card of the first release.
        let old = try JSONDecoder().decode(NahjLiveState.self, from: Data(#"{"pending":2,"risk":3,"arabic":true,"kind":"refund","top":"a"}"#.utf8))
        XCTAssertNil(old.moment)
        XCTAssertEqual(NahjLiveFace.make(state: old, now: now).moment, .approvals)
        // A newer server's unknown moment is skipped, never guessed.
        let list = Data(#"{"moments":[{"kind":"future","eventKey":"future:1","state":{"pending":1,"risk":0,"arabic":true}},{"kind":"escalated","eventKey":"escalated:2","state":{"pending":0,"risk":0,"arabic":true,"n":2}}]}"#.utf8)
        XCTAssertEqual(NahjLiveCalm.decode(list)?.map(\.kind), [.escalated])
        XCTAssertNil(NahjLiveCalm.decode(Data("nope".utf8)))
    }

    // MARK: Section 10 scenarios

    /// Scenario: app fully closed. The card on the phone was written by the server; the app on its next launch reads the same
    /// state and draws the same face (no local state is needed).
    func testScenarioAppClosedTheServersStateIsEnough() throws {
        let s = try contract().states["emergency"]!
        let f = NahjLiveFace.make(state: s, now: Date(timeIntervalSinceReferenceDate: 818_757_600 + 600), staleDate: Date(timeIntervalSinceReferenceDate: 818_757_600 + 3 * 3600))
        XCTAssertEqual(f.hero, .timer(Date(timeIntervalSinceReferenceDate: 818_757_600)), "a running clock from the stop's own time")
        XCTAssertEqual(f.tone, .urgent)
        XCTAssertEqual(f.stateWord, "عاجل", "urgency is said in a word, not only a colour")
    }

    /// Scenario: offline and stale. A count older than its stale date is drawn as old; much older, not at all; never as current.
    func testScenarioOfflineStaleIsDrawnOld() {
        let s = state(.escalated, n: 4)
        let stale = now.addingTimeInterval(-60)
        let f = NahjLiveFace.make(state: s, now: now, staleDate: stale)
        XCTAssertTrue(f.old)
        XCTAssertEqual(f.tone, .muted)
        XCTAssertEqual(f.hero, .word("قراءة قديمة"))
        XCTAssertFalse(f.spoken().contains("4"), "the old count is not read out as current")
        let system = NahjLiveFace.make(state: s, now: now, stale: true)
        XCTAssertTrue(system.old, "the system's own stale flag counts too")
        // A timer card never keeps a clock running for something that may have ended.
        let timed = NahjLiveFace.make(state: state(.emergency, since: now.addingTimeInterval(-600)), now: now, staleDate: stale)
        if case .timer = timed.hero { XCTFail("an old reading shows no clock") }
        // A final result is a fact about the past: never «old».
        let final = NahjLiveFace.make(state: state(.request, stage: "approved"), now: now, staleDate: stale)
        XCTAssertFalse(final.old)
        XCTAssertTrue(final.isFinal)
    }

    /// Scenario: static for two hours (nothing changed, the app is closed). The server's heartbeat refreshes at 2 hours and the
    /// stale date is 3: at 2h the card is fresh, at 3h it says so, at much later it shows no number.
    func testScenarioStaticTwoHoursStaysTrueThenSaysOld() {
        let born = now
        let stale = born.addingTimeInterval(NahjLiveRules.staleAfter)
        let s = state(.escalated, n: 3)
        XCTAssertFalse(NahjLiveFace.make(state: s, now: born.addingTimeInterval(2 * 3600), staleDate: stale).old)
        XCTAssertTrue(NahjLiveFace.make(state: s, now: stale.addingTimeInterval(1), staleDate: stale).old)
        if case .number(let n) = NahjLiveFace.make(state: s, now: stale.addingTimeInterval(2 * 3600), staleDate: stale).hero { XCTAssertEqual(n, "—") }
    }

    /// Scenario: relaunch from memory. What the person hid and said survives a relaunch (the kit's JSON memory); a phone that
    /// already ran the first release is not asked; a fresh install is asked once, only at a decisive moment.
    func testScenarioRelaunchFromMemory() {
        let store = memory("nahj.test.relaunch")
        var hide = LiveHideMemory()
        _ = hide.hide(eventKey: "escalated:2", kind: NahjMoment.escalated.metricKind, now: now)
        store.save(hide, "hide")
        var settings = LiveCalmSettings(); settings.quiet = LiveQuietHours(enabled: true, startMinute: 1320, endMinute: 420)
        store.save(settings, "settings")
        let back: LiveHideMemory = store.load("hide", default: LiveHideMemory())
        let backSettings: LiveCalmSettings = store.load("settings", default: LiveCalmSettings())
        let picked = NahjLiveCalm.pick([moment(.escalated, key: "escalated:2"), moment(.training, key: "training:1")], hide: back, settings: backSettings)
        XCTAssertEqual(picked.primary?.kind, .training, "the hidden moment stays hidden after a relaunch")
        XCTAssertEqual(NahjLiveCalm.serverFields(settings: backSettings, hide: back, tz: TimeZone(secondsFromGMT: 10_800)!, now: now)["quiet"], "1320-420")
        // Permission: an existing user keeps their cards, a new one is asked once.
        XCTAssertEqual(NahjLiveCalm.permissionStatus(answeredYes: nil, hadFirstRelease: true), .allowed)
        XCTAssertEqual(NahjLiveCalm.permissionStatus(answeredYes: nil, hadFirstRelease: false), .notDetermined)
        XCTAssertEqual(NahjLiveCalm.permissionStatus(answeredYes: false, hadFirstRelease: true), .denied, "an answer wins")
        let one = NahjLiveCalm.pick([moment(.training)], hide: LiveHideMemory(), settings: LiveCalmSettings())
        XCTAssertFalse(NahjLiveCalm.worthyEvent(one), "a calm moment never earns the question")
        let decisive = NahjLiveCalm.pick([moment(.approvals)], hide: LiveHideMemory(), settings: LiveCalmSettings())
        XCTAssertTrue(NahjLiveCalm.worthyEvent(decisive))
        let permission = LivePermissionState()
        XCTAssertEqual(permission.decide(worthyEvent: true, status: .notDetermined), .ask)
        XCTAssertEqual(NahjLiveCalm.recordingAsked(permission, shown: false, now: now).askedAt, nil, "not shown means not asked")
        let asked = NahjLiveCalm.recordingAsked(permission, shown: true, now: now)
        XCTAssertEqual(asked.decide(worthyEvent: true, status: .notDetermined), .skip(.alreadyAsked))
        XCTAssertFalse(NahjLiveCalm.worthyEvent(NahjLiveCalm.pick([moment(.emergency, final: true)], hide: LiveHideMemory(), settings: LiveCalmSettings())), "a result never asks")
    }

    /// Scenario: two moments at once. One card, and the other is the chip «و1 غيرها».
    func testScenarioTwoMomentsOneCardAndAChip() {
        let picked = NahjLiveCalm.pick([moment(.teaching), moment(.approvals)], hide: LiveHideMemory(), settings: LiveCalmSettings())
        XCTAssertEqual(picked.primary?.kind, .approvals, "needs-you beats follow-only")
        XCTAssertEqual(picked.others, 1)
        let shown = NahjLiveCalm.shown(picked)!
        XCTAssertEqual(shown.others, 1)
        XCTAssertEqual(NahjLiveFace.make(state: shown, now: now).chip, "و1 غيرها")
        XCTAssertEqual(NahjLiveFace.make(state: { var s = shown; s.arabic = false; return s }(), now: now).chip, "+1 more")
        XCTAssertNil(NahjLiveFace.make(state: state(.approvals), now: now).chip)
        // Three and more never grow the chip past two digits.
        XCTAssertEqual(NahjLiveFace.Words.chip(250, arabic: true), "و99 غيرها")
    }

    /// Scenario: hide, then a new event. «إخفاء» hides THIS moment; the next event of the same kind shows again; three hides of a
    /// kind ask once whether to stop it, and never twice.
    func testScenarioHideThenANewEvent() {
        var hide = LiveHideMemory()
        XCTAssertEqual(hide.hide(eventKey: "approvals:100", kind: NahjMoment.approvals.metricKind, now: now), .hidden)
        let a = NahjLiveCalm.pick([moment(.approvals, key: "approvals:100")], hide: hide, settings: LiveCalmSettings())
        XCTAssertNil(a.primary)
        let b = NahjLiveCalm.pick([moment(.approvals, key: "approvals:200")], hide: hide, settings: LiveCalmSettings())
        XCTAssertEqual(b.primary?.eventKey, "approvals:200", "a newer request shows again")
        XCTAssertEqual(hide.hide(eventKey: "approvals:200", kind: NahjMoment.approvals.metricKind, now: now), .hidden)
        XCTAssertEqual(hide.hide(eventKey: "approvals:300", kind: NahjMoment.approvals.metricKind, now: now), .askToStop(kind: "nahj.approvals"))
        XCTAssertEqual(hide.hide(eventKey: "approvals:400", kind: NahjMoment.approvals.metricKind, now: now), .hidden, "asked once, ever")
        // A switched-off kind never shows; its neighbours do.
        var settings = LiveCalmSettings(); settings.setCard(NahjMoment.escalated.metricKind, on: false)
        XCTAssertEqual(NahjLiveCalm.pick([moment(.escalated), moment(.connector)], hide: LiveHideMemory(), settings: settings).primary?.kind, .connector)
    }

    /// Scenario: two devices. Both send the same fields, so the server keeps the same silence and the same memory for each; what
    /// one hid is in the other's `follows` once it registers.
    func testScenarioTwoDevicesSendTheSameFields() {
        var hide = LiveHideMemory()
        _ = hide.hide(eventKey: "approvals:100", kind: NahjMoment.approvals.metricKind, now: now)
        _ = hide.hide(eventKey: "emergency:900", kind: NahjMoment.emergency.metricKind, now: now.addingTimeInterval(5))
        var settings = LiveCalmSettings()
        settings.setAlerts(NahjMoment.approvals.metricKind, on: false)
        settings.setAlerts(NahjMoment.escalated.metricKind, on: false)
        let tz = TimeZone(secondsFromGMT: 10_800)!
        let one = NahjLiveCalm.serverFields(settings: settings, hide: hide, tz: tz, now: now)
        let two = NahjLiveCalm.serverFields(settings: settings, hide: hide, tz: tz, now: now)
        XCTAssertEqual(one, two)
        XCTAssertEqual(one["cap"], "2")
        XCTAssertEqual(one["tz"], "10800")
        XCTAssertEqual(one["mute"], "approvals", "only a decisive kind's sound can be muted; the rest are silent anyway")
        XCTAssertEqual(one["follows"], "emergency:900,approvals:100", "newest first")
        // At most eight keys, and none that could break the list.
        var many = LiveHideMemory()
        for i in 0..<20 { _ = many.hide(eventKey: "escalated:\(i)", kind: NahjMoment.escalated.metricKind, now: now.addingTimeInterval(Double(i))) }
        XCTAssertEqual(NahjLiveCalm.serverFields(settings: LiveCalmSettings(), hide: many, tz: tz, now: now)["follows"]?.split(separator: ",").count, 8)
    }

    // MARK: The faces

    func testFacesForEveryMoment() {
        let since = now.addingTimeInterval(-2700)
        // Approvals: as the first release said it, with its count as the hero, its risk in a word, its oldest as a clock.
        let a = NahjLiveFace.make(state: NahjLiveState(pending: 3, since: since, risk: 3, arabic: true, kind: "refund", top: "a"), now: now)
        XCTAssertEqual(a.hero, .number("3"))
        XCTAssertEqual(a.stateWord, NahjLiveWords.risk(3, arabic: true))
        XCTAssertEqual(a.tone, .urgent)
        XCTAssertEqual(a.footTimer, since)
        XCTAssertEqual(a.destination, "review")
        // A decision card never counts as final; a request's result does and carries no clock.
        let approved = NahjLiveFace.make(state: state(.request, stage: "approved"), now: now)
        XCTAssertEqual(approved.hero, .word("اعتُمد طلبك"))
        XCTAssertEqual(NahjLiveFace.make(state: state(.request, stage: "rejected"), now: now).hero, .word("لم يُعتمد طلبك"))
        let resumed = NahjLiveFace.make(state: state(.emergency, stage: "resumed"), now: now)
        XCTAssertEqual(resumed.hero, .word("استؤنف العمل"))
        XCTAssertEqual(resumed.tone, .done)
        // A clock never starts in the future and is never 0:00: a start in the future says a word instead.
        let future = NahjLiveFace.make(state: state(.teaching, since: now.addingTimeInterval(90)), now: now)
        XCTAssertEqual(future.hero, .word("تُسجَّل"))
        XCTAssertEqual(NahjLiveFace.make(state: state(.teaching, since: since), now: now).hero, .timer(since))
        // Arabic counted nouns.
        XCTAssertEqual(NahjLiveFace.Words.skillsStopped(1, arabic: true), "أُوقفت مهارة واحدة")
        XCTAssertEqual(NahjLiveFace.Words.skillsStopped(2, arabic: true), "أُوقفت مهارتان")
        XCTAssertEqual(NahjLiveFace.Words.skillsStopped(7, arabic: true), "أُوقفت 7 مهارات")
        XCTAssertEqual(NahjLiveFace.Words.skillsStopped(12, arabic: true), "أُوقفت 12 مهارة")
        XCTAssertEqual(NahjLiveFace.Words.skillsStopped(1, arabic: false), "1 skill stopped")
        // English.
        XCTAssertEqual(NahjLiveFace.make(state: state(.connector, arabic: false), now: now).hero, .word("In trouble"))
    }

    func testEveryMomentOpensARealScreenAndSaysItsDestinationOnce() {
        let sections = Set(NahjSection.allCases.map(\.rawValue)).union(["review"])
        for m in NahjMoment.allCases { XCTAssertTrue(sections.contains(NahjLiveFace.Words.destination(m)), m.rawValue) }
    }

    // MARK: Every string on the Lock Screen

    func testTheVocabularyIsWordsAndCountsOnly() {
        for arabic in [true, false] {
            let all = NahjLiveFace.vocabulary(arabic: arabic)
            XCTAssertGreaterThan(all.count, 30)
            for s in all {
                XCTAssertFalse(s.contains("@"), s)
                XCTAssertFalse(s.lowercased().contains("http"), s)
                XCTAssertNil(s.range(of: "[٠-٩۰-۹]", options: .regularExpression), "Latin digits only: \(s)")
                XCTAssertNil(s.range(of: "\\d{3,}", options: .regularExpression), "no long number (a phone, an id, an amount): \(s)")
                for bad in ["KWD", "KD", "$", "د.ك", "دينار", "ريال", "amount", "invoice", "فاتورة", "payment", "دفع", "loyalty", "نقاط"] {
                    XCTAssertFalse(s.contains(bad), "\(bad) in \(s)")
                }
            }
        }
    }

    /// Every string that can reach a Lock Screen is listed in apple/LIVE_ACTIVITY.md. A new string without its line in the doc fails here.
    func testEveryLockScreenStringIsListedInTheDoc() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("LIVE_ACTIVITY.md")
        let doc = try String(contentsOf: url, encoding: .utf8)
        for arabic in [true, false] {
            for s in NahjLiveFace.vocabulary(arabic: arabic) { XCTAssertTrue(doc.contains(s), "missing from LIVE_ACTIVITY.md: \(s)") }
        }
    }

    func testNothingRisesToUrgentUnlessTheMomentIsDecisive() {
        // Tone «urgent» (the rose colour) belongs to the emergency stop and to critical approvals only.
        for m in NahjMoment.allCases where m != .emergency && m != .approvals {
            XCTAssertNotEqual(NahjLiveFace.make(state: state(m, since: now.addingTimeInterval(-60)), now: now).tone, .urgent, m.rawValue)
        }
    }

    func testMetricsAcceptOnlyTheRegisteredKinds() {
        var m = LiveMetrics()
        for k in NahjMoment.allCases { XCTAssertTrue(m.record(.shown, kind: k.metricKind, allowed: NahjLiveCalm.metricKinds)) }
        XCTAssertFalse(m.record(.shown, kind: "nahj.case-4821", allowed: NahjLiveCalm.metricKinds), "an id never becomes a kind")
        XCTAssertFalse(m.record(.hidden, kind: "nahj.ahmad", allowed: NahjLiveCalm.metricKinds), "a name never becomes a kind")
    }

    func testDecidedFallbackIsNothingOrOneQuietNotification() {
        var settings = LiveCalmSettings()
        settings.setCard(NahjMoment.approvals.metricKind, on: false)
        let visible = NahjLiveCalm.fallback(kind: .approvals, cardVisible: true, alreadyNotified: false, settings: settings, now: now)
        XCTAssertEqual(visible, .liveCard)
        XCTAssertNotEqual(NahjLiveCalm.fallback(kind: .escalated, cardVisible: false, alreadyNotified: true, settings: settings, now: now), .liveCard)
    }
}
