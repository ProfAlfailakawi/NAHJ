import XCTest
@testable import NahjLogic

final class NahjGlanceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func briefing(account: String = "a1", role: String = "admin", at: Date) -> NahjBriefing {
        NahjBriefing(account: account, role: role, updatedAt: at, headline: "h", detail: "d", primary: 1, primaryLabel: "p",
                     secondary: 4, secondaryLabel: "s", destination: "today", arabic: true,
                     approvals: [NahjApprovalRef(id: "x", kind: "استرداد", risk: 2, requestedAt: at.addingTimeInterval(-60))])
    }
    private let server = NahjGlance(english: false, approvals: .init(n: 3, risk: 1), work: .init(open: 9, escalated: 2),
                                    health: .init(running: 5, stopped: 1, paused: true, pausedAt: 1_799_000_000))

    func testServerShapeDecodes() throws {
        let json = #"{"english":true,"approvals":{"n":1,"risk":2,"since":1800000000,"items":[{"id":"a","kind":"money","risk":2}]},"work":{"open":2,"escalated":0,"next":{"code":"WK-1","label":"Quote","state":"queued"}},"health":{"running":1,"stopped":0,"paused":false}}"#
        let g = try JSONDecoder().decode(NahjGlance.self, from: Data(json.utf8))
        XCTAssertEqual(g.work?.next?.code, "WK-1")
        XCTAssertEqual(g.approvals?.items.first?.kind, "money")
    }

    func testAnOldHealthIsNeverShownUnderANewerBriefing() {
        let old = GlanceSaved(reading: server, hash: "h", checkedAt: now.addingTimeInterval(-2 * 3600))
        let patched = NahjGlance.current(saved: old, briefing: briefing(at: now), now: now)!
        XCTAssertNil(patched.reading.health)
        XCTAssertNil(patched.reading.work?.next)
        let recent = GlanceSaved(reading: server, hash: "h", checkedAt: now.addingTimeInterval(-600))
        XCTAssertEqual(NahjGlance.current(saved: recent, briefing: briefing(at: now), now: now)!.reading.health, server.health)
        XCTAssertEqual(NahjGlance.current(saved: recent, briefing: briefing(at: now.addingTimeInterval(-900)), now: now)!.reading, server)
    }

    func testAWidgetAlreadyPlacedIsNotBlankBeforeTheFirstReading() {
        let found = NahjGlance.current(saved: nil, briefing: briefing(at: now), now: now)!
        XCTAssertEqual(found.reading.approvals?.n, 1)
        XCTAssertEqual(found.reading.work?.open, 4)
        XCTAssertNil(NahjGlance.current(saved: nil, briefing: briefing(account: "", at: now), now: now))
        XCTAssertNil(NahjGlance(briefing: briefing(role: "operator", at: now)).approvals.flatMap { $0.n == 0 ? $0 : nil })
    }

    func testThePhoneReadingUsesTheServersKindsAndTotals() {
        var b = briefing(at: now)
        b.approvals[0].group = "refund"; b.waiting = 12; b.oldest = now.addingTimeInterval(-7200)
        let a = NahjGlance(briefing: b).approvals!
        XCTAssertEqual([a.n, a.since!], [12, Int(now.timeIntervalSince1970) - 7200])
        XCTAssertEqual(a.items.first?.kind, "refund")
    }

    func testAnIdleWidgetReloadsBeforeItsReadingTurnsOld() {
        XCTAssertLessThan(NahjGlance.reload(now: now, active: false, failed: false), now.addingTimeInterval(NahjGlance.limits.old))
        XCTAssertEqual(NahjGlance.reload(now: now, active: true, failed: false), now.addingTimeInterval(1800))
    }

    func testAgesAndFocus() {
        let at = now
        XCTAssertEqual(NahjGlance.limits.age(of: at, at: at.addingTimeInterval(59 * 60)), .fresh)
        XCTAssertEqual(NahjGlance.limits.age(of: at, at: at.addingTimeInterval(61 * 60)), .old)
        XCTAssertEqual(NahjGlanceState.of((server, at), now: at.addingTimeInterval(3 * 3600)).shown, nil)
        XCTAssertNil(server.masked(showApprovals: false).approvals)
        XCTAssertEqual(server.masked(showApprovals: false).health, server.health)
    }

    func testWords() {
        XCTAssertEqual(NahjGlanceWords.waiting(2, english: false), "ختمان ينتظرانك")
        XCTAssertEqual(NahjGlanceWords.age(since: Int(now.timeIntervalSince1970) - 7200, now: now, english: true), "2h")
        XCTAssertEqual(NahjGlanceWords.health(server.health!, english: true), "Emergency stop on")
    }
}
