import XCTest
@testable import WatchLogic

/// What NAHJ says on the wrist, by role: the person who decides (count, kind and age, the emergency stop, escalated tasks),
/// the employee (their task's percent and their request's stage), anyone else (nothing). The seven states, the two calls of
/// section 6.9 and the mandatory scenarios of section 11.
final class NahjWristTests: XCTestCase {
    private let zone = TimeZone(identifier: "Asia/Kuwait")!
    /// 2027-01-15 11:00 in Kuwait.
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func approval(_ kind: String = "money", risk: Int = 2, ago: TimeInterval? = 3600, status: String = "pending",
                          mine: Bool = false, decidable: Bool = true, work: String = "") -> NahjWristApproval {
        NahjWristApproval(kind: kind, risk: risk, askedAt: ago.map { t0.addingTimeInterval(-$0) }, status: status, mine: mine,
                          decidable: decidable, workItemID: work)
    }

    private func decider(_ rows: [NahjWaitingRow], emergency: Bool = false, escalated: Int = 0, readAt: Date? = nil) -> WatchSnapshot {
        let at = readAt ?? t0
        return NahjWristBuilder.snapshot(NahjWristInput(role: .decider, waiting: rows, emergencyOn: emergency,
                                                        emergencySince: emergency ? at.addingTimeInterval(-600) : nil,
                                                        skillsStopped: emergency ? 4 : 0, escalated: escalated),
                                         readAt: at, now: at, zone: zone)
    }

    private func rows(_ n: Int) -> [NahjWaitingRow] {
        (0..<n).map { NahjWaitingRow(kind: "other", risk: $0 % 4, askedAt: t0.addingTimeInterval(TimeInterval(-60 * ($0 + 1)))) }
    }

    // MARK: Roles

    func testRolesFailClosed() {
        XCTAssertEqual(NahjWristRole.of("admin"), .decider)
        XCTAssertEqual(NahjWristRole.of("owner"), .decider)
        XCTAssertEqual(NahjWristRole.of("Manager"), .decider)
        XCTAssertEqual(NahjWristRole.of("operator"), .employee)
        for r in ["viewer", "partner", "", nil, "superuser"] { XCTAssertEqual(NahjWristRole.of(r), NahjWristRole.none) }
    }

    func testTheDeciderNeverSeesWhatTheyRaisedNorWhatTheyCannotDecide() {
        let list = [approval(), approval(mine: true), approval(decidable: false), approval(ago: nil), approval(status: "approved")]
        let input = NahjWristInputBuild.input(role: "owner", demo: false, approvals: list, progress: [:], moments: nil, now: t0)
        XCTAssertEqual(input.waiting.count, 1)
        XCTAssertEqual(input.request, NahjRequestStage.none)
        XCTAssertNil(input.percent)
    }

    func testTheEmployeeSeesOnlyTheirOwnLatestRequestAndItsCase() {
        let list = [approval(status: "approved", mine: true, work: "w1").with(ago: 7200),
                    approval(status: "pending", mine: true, work: "w2").with(ago: 600),
                    approval(status: "pending")]
        let moments = NahjWristMoments(emergencyOn: true, emergencySince: t0, skillsStopped: 3, escalated: 2)
        let input = NahjWristInputBuild.input(role: "operator", demo: false, approvals: list, progress: ["w1": 100, "w2": 60], moments: moments, now: t0)
        XCTAssertEqual(input.request, .waiting)
        XCTAssertEqual(input.percent, 60)
        XCTAssertTrue(input.waiting.isEmpty)
        XCTAssertFalse(input.emergencyOn)
        XCTAssertEqual(input.escalated, 0)
    }

    func testADemonstrationAndOtherRolesSendNothing() {
        let list = [approval(), approval(mine: true, work: "w")]
        for (role, demo) in [("owner", true), ("viewer", false), ("partner", false)] {
            let input = NahjWristInputBuild.input(role: role, demo: demo, approvals: list, progress: ["w": 50],
                                                  moments: NahjWristMoments(emergencyOn: true, emergencySince: t0, skillsStopped: 1, escalated: 1), now: t0)
            XCTAssertEqual(input, NahjWristInput(role: .none))
            let s = NahjWristBuilder.snapshot(input, readAt: t0, now: t0, zone: zone)
            XCTAssertEqual(s.items.filter { $0.source == NahjWristBuilder.rowSource }.count, 0)
            XCTAssertEqual(NahjWrist.face(s, at: t0), .state(.empty))
        }
    }

    func testFactsAreFilteredByRoleEvenWhenTheInputCarriesMore() {
        let mixed = NahjWristInput(role: .employee, waiting: rows(3), emergencyOn: true, emergencySince: t0, skillsStopped: 2, escalated: 5,
                                   request: .rejected, percent: 140)
        let s = NahjWristBuilder.snapshot(mixed, readAt: t0, now: t0, zone: zone)
        let f = NahjWrist.facts(of: s)
        XCTAssertEqual(f, NahjWristFacts(role: .employee, request: .rejected, percent: 100))
        XCTAssertEqual(s.term, "n1;r=e;q=3;p=100")
        XCTAssertTrue(NahjWrist.rows(of: s).isEmpty)
        let d = NahjWristBuilder.snapshot(NahjWristInput(role: .decider, waiting: rows(2), request: .approved, percent: 40), readAt: t0, now: t0, zone: zone)
        XCTAssertEqual(d.term, "n1;r=d;w=2;e=0;es=0;k=0;x=0")
    }

    // MARK: What crosses

    func testOnlyTheClosedKindsAndNoFreeTextCross() throws {
        let leak = NahjWaitingRow(kind: "إرسال عرض سعر 450 د.ك إلى أحمد +96550000000", risk: 9, askedAt: t0.addingTimeInterval(-60))
        XCTAssertEqual(leak.kind, "other")
        XCTAssertEqual(leak.risk, 3)
        let s = decider([leak, NahjWaitingRow(kind: "refund", risk: 1, askedAt: nil)])
        for item in s.items {
            XCTAssertEqual(item.title, "")
            XCTAssertEqual(item.place, "")
            if item.source == NahjWristBuilder.rowSource { XCTAssertTrue(NahjWristKind.all.contains(item.code)) }
        }
        let wire = try XCTUnwrap(String(data: try XCTUnwrap(s.encoded()), encoding: .utf8))
        for bad in ["أحمد", "96550000000", "عرض", "د.ك"] { XCTAssertFalse(wire.contains(bad), "\(bad) crossed") }
    }

    func testTheListIsTheMostUrgentFirstAndAtMostEight() {
        let s = decider(rows(100))
        let list = NahjWrist.rows(of: s)
        XCTAssertEqual(list.count, NahjWristBuilder.maxRows)
        XCTAssertEqual(list.first?.risk, 3)
        XCTAssertEqual(NahjWrist.facts(of: s).waiting, 100)
        XCTAssertEqual(NahjWrist.beyond(of: s), 92)
        XCTAssertEqual(NahjWrist.face(s, at: t0), .waiting(count: 100, emergency: false, escalated: 0))
        XCTAssertEqual(NahjWristText(arabic: true).waitingFor(100), "بانتظارك: 99+")
        XCTAssertLessThanOrEqual(s.items.count, WatchSnapshot.limit)
    }

    func testTheRowsKeepTheirAgeAndStayOutOfTheKitsDay() throws {
        let asked = t0.addingTimeInterval(-2 * 3600)
        let s = decider([NahjWaitingRow(kind: "records", risk: 2, askedAt: asked)])
        let back = try XCTUnwrap(WatchSnapshot.decoded(try XCTUnwrap(s.encoded())))
        XCTAssertEqual(NahjWrist.rows(of: back), [NahjWaitingRow(kind: "records", risk: 2, askedAt: asked)])
        XCTAssertEqual(NahjWrist.oldest(of: back), asked)
        // Only the marker belongs to today: the kit's focus is the marker, never a request.
        XCTAssertEqual(back.items(on: t0).map(\.source), [NahjWristBuilder.markSource])
    }

    func testTheFaceMovesOnlyWhenWhatItSaysChanges() {
        let a = decider(rows(3))
        let same = decider(rows(3), readAt: t0.addingTimeInterval(120))
        let more = decider(rows(4), readAt: t0.addingTimeInterval(120))
        let stop = decider(rows(3), emergency: true, readAt: t0.addingTimeInterval(120))
        XCTAssertFalse(WatchSnapshot.focusChanged(from: a, to: same, at: t0.addingTimeInterval(120)))
        XCTAssertTrue(WatchSnapshot.focusChanged(from: a, to: more, at: t0.addingTimeInterval(120)))
        XCTAssertTrue(WatchSnapshot.focusChanged(from: a, to: stop, at: t0.addingTimeInterval(120)))
    }

    func testTheTermRoundTripsAndAnythingElseIsNothing() {
        let f = NahjWristFacts(role: .decider, waiting: 4, emergencyOn: true, emergencySince: 1_799_999_000, skillsStopped: 3, escalated: 2)
        XCTAssertEqual(NahjWristFacts(term: f.term), f)
        XCTAssertNil(NahjWristFacts(term: "w1;d=3"))
        XCTAssertEqual(NahjWristFacts(term: "n1;r=z;w=4"), NahjWristFacts())
        // A stop that is off carries no start and no count.
        XCTAssertEqual(NahjWristFacts(role: .decider, emergencyOn: false, emergencySince: 5, skillsStopped: 3).term, "n1;r=d;w=0;e=0;es=0;k=0;x=0")
    }

    // MARK: The seven states and the scenarios of section 11

    func testFirstRunSignedOutAndAnOldReading() {
        XCTAssertEqual(NahjWrist.face(nil, at: t0), .state(.waiting))
        XCTAssertEqual(NahjWrist.face(.signedOut(at: t0, zone: zone), at: t0), .state(.signedOut))
        let yesterday = decider(rows(2), readAt: t0.addingTimeInterval(-26 * 3600))
        XCTAssertEqual(NahjWrist.face(yesterday, at: t0), .state(.stale(yesterday.readAt)))
        // Three hours without a new reading: the count is no longer drawn.
        let s = decider(rows(2))
        XCTAssertEqual(NahjWrist.face(s, at: t0.addingTimeInterval(3 * 3600 - 1)), .waiting(count: 2, emergency: false, escalated: 0))
        XCTAssertEqual(NahjWrist.face(s, at: t0.addingTimeInterval(3 * 3600 + 1)), .state(.stale(t0)))
        XCTAssertEqual(NahjWrist.relevance(s, at: t0.addingTimeInterval(4 * 3600)), 0)
    }

    func testTheOldLineSaysWhenAndNeverZero() {
        let text = NahjWristText(arabic: true)
        let lines = text.card(for: .stale(t0), now: t0.addingTimeInterval(4 * 3600), zone: zone)
        XCTAssertEqual(lines?.title, "قراءة قديمة")
        XCTAssertEqual(lines?.footnote, "آخر تحديث اليوم 11:00")
        XCTAssertEqual(text.age(-30), "الآن")
    }

    func testSwitchingToAnotherRoleReplacesTheWholeReading() {
        let before = decider(rows(5), emergency: true, escalated: 2)
        let after = NahjWristBuilder.snapshot(NahjWristInput(role: .employee, request: .waiting, percent: 30), readAt: t0.addingTimeInterval(60),
                                             now: t0.addingTimeInterval(60), zone: zone)
        XCTAssertTrue(after.isNewer(than: before))
        XCTAssertEqual(NahjWrist.face(after, at: t0.addingTimeInterval(60)), .mine(percent: 30, stage: .waiting))
        XCTAssertTrue(NahjWrist.rows(of: after).isEmpty)
        XCTAssertTrue(WatchSnapshot.focusChanged(from: before, to: after, at: t0.addingTimeInterval(60)))
    }

    func testTheEmployeeFaceSaysOneThing() {
        let t = NahjWristText(arabic: true)
        XCTAssertEqual(t.mineLine(percent: 60, stage: .waiting), "مهمتي: 60%")
        XCTAssertEqual(t.mineLine(percent: nil, stage: .approved), "طلبك: اعتُمد")
        XCTAssertEqual(t.mineLine(percent: nil, stage: .rejected), "طلبك: لم يُعتمد")
        XCTAssertEqual(t.mineLine(percent: nil, stage: .none), "لا شيء")
        XCTAssertEqual(NahjWristText(arabic: false).mineLine(percent: 60, stage: .none), "My task: 60%")
    }

    // MARK: Smart Stack

    func testTheStackRisesForTheStopThenEscalationThenAgeingRequests() {
        XCTAssertEqual(NahjWrist.relevance(decider(rows(1), emergency: true), at: t0), 1)
        XCTAssertEqual(NahjWrist.relevance(decider(rows(1), escalated: 1), at: t0), 0.8)
        let old = decider([NahjWaitingRow(kind: "other", risk: 0, askedAt: t0.addingTimeInterval(-2 * 3600))])
        let fresh = decider([NahjWaitingRow(kind: "other", risk: 0, askedAt: t0.addingTimeInterval(-60))])
        XCTAssertGreaterThan(NahjWrist.relevance(old, at: t0), NahjWrist.relevance(fresh, at: t0))
        XCTAssertEqual(NahjWrist.relevance(decider([]), at: t0), 0)
        XCTAssertEqual(NahjWrist.relevantSpans(decider([]), from: t0), [])
        XCTAssertEqual(NahjWrist.relevantSpans(old, from: t0), [DateInterval(start: t0, end: t0.addingTimeInterval(3 * 3600))])
        XCTAssertEqual(NahjWrist.timelineDates(old, from: t0).first, t0)
        XCTAssertTrue(NahjWrist.timelineDates(old, from: t0).contains(t0.addingTimeInterval(3 * 3600)))
    }

    // MARK: The two calls (section 6.9)

    func testTheEmergencyStopCallsOncePerStopAndOnlyWhenFresh() {
        let s = decider(rows(1), emergency: true)
        let r = NahjWristCues.evaluate(s, seen: nil, at: t0.addingTimeInterval(60))
        XCTAssertEqual(r.candidates, [NahjWristCue(id: "nahj.emergency.\(Int(t0.timeIntervalSince1970) - 600)", kind: .call)])
        XCTAssertEqual(NahjWristCues.evaluate(s, seen: r.seen, at: t0.addingTimeInterval(16 * 60)).candidates, [])
        // The kit's ledger keeps the id: the same stop arriving again is silent.
        var ledger = WatchHapticLedger()
        XCTAssertEqual(WatchHapticPolicy.take(eventID: r.candidates[0].id, at: t0, zone: zone, ledger: &ledger), .play)
        XCTAssertEqual(WatchHapticPolicy.take(eventID: r.candidates[0].id, at: t0.addingTimeInterval(60), zone: zone, ledger: &ledger), .alreadyPlayed)
    }

    func testEscalatedTasksCallOnlyWhenTheyRise() {
        let first = NahjWristCues.evaluate(decider(rows(1), escalated: 1), seen: nil, at: t0)
        XCTAssertEqual(first.candidates, [], "the first reading is not news")
        let rise = NahjWristCues.evaluate(decider(rows(1), escalated: 3, readAt: t0.addingTimeInterval(60)), seen: first.seen, at: t0.addingTimeInterval(60))
        XCTAssertEqual(rise.candidates.map(\.kind), [.call])
        let fall = NahjWristCues.evaluate(decider(rows(1), escalated: 2, readAt: t0.addingTimeInterval(120)), seen: rise.seen, at: t0.addingTimeInterval(120))
        XCTAssertEqual(fall.candidates, [])
        XCTAssertEqual(fall.seen?.escalated, 2)
    }

    func testTwoEventsAtOnceGiveOneTapAtMost() {
        let seen = NahjWristSeen(escalated: 0, day: WatchSnapshot.dayKey(t0, zone: zone))
        let both = NahjWristCues.evaluate(decider(rows(1), emergency: true, escalated: 2), seen: seen, at: t0)
        XCTAssertEqual(both.candidates.map(\.id).first?.hasPrefix("nahj.emergency."), true)
        XCTAssertEqual(both.candidates.count, 2, "the engine plays the first one the kit lets through, and stops")
    }

    func testNoTapForEmployeesOldReadingsOrAfterSignOut() {
        let employee = NahjWristBuilder.snapshot(NahjWristInput(role: .employee, request: .approved), readAt: t0, now: t0, zone: zone)
        XCTAssertEqual(NahjWristCues.evaluate(employee, seen: nil, at: t0).candidates, [])
        let seen = NahjWristSeen(escalated: 0, day: WatchSnapshot.dayKey(t0, zone: zone))
        let old = decider(rows(1), emergency: true, escalated: 5, readAt: t0.addingTimeInterval(-4 * 3600))
        let r = NahjWristCues.evaluate(old, seen: seen, at: t0)
        XCTAssertEqual(r.candidates, [])
        XCTAssertEqual(r.seen, seen, "an old reading does not move the memory")
        XCTAssertNil(NahjWristCues.evaluate(.signedOut(at: t0, zone: zone), seen: seen, at: t0).seen)
    }
}

private extension NahjWristApproval {
    func with(ago: TimeInterval) -> NahjWristApproval {
        var a = self
        a.askedAt = Date(timeIntervalSince1970: 1_800_000_000 - ago)
        return a
    }
}
