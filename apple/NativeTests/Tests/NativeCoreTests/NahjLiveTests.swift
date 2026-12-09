import XCTest
@testable import NativeKit
@testable import NahjLogic

/// The approvals Live Activity: when it exists, what it carries, when it ends.
final class NahjLiveTests: XCTestCase {
    private let now = NahjLiveBuild.parse("2026-12-07T12:00:00.000Z")!

    private func bundle(_ approvals: [String]) throws -> NTodayBundle {
        let json = #"{"today":{},"approvals":[\#(approvals.joined(separator: ","))],"proposals":[],"work":[]}"#
        return try KitAPI.decode(NTodayBundle.self, from: Data(json.utf8))
    }
    private func a(_ id: String, risk: String, at: String, status: String = "pending") -> String {
        #"{"id":"\#(id)","workTitle":"قضية خالد السرية","actionName":"إرسال رد للعميل","status":"\#(status)","riskLevel":"\#(risk)","requestedAt":"\#(at)"}"#
    }

    func testNothingWaitingMeansNoActivity() throws {
        XCTAssertNil(NahjLiveBuild.state(bundle: try bundle([]), arabic: true, now: now))
        XCTAssertNil(NahjLiveBuild.state(bundle: try bundle([a("x", risk: "high", at: "2026-12-07T10:00:00Z", status: "approved")]), arabic: true, now: now),
                     "a decided request is not an event")
    }

    func testCountsOldestAndHighestRisk() throws {
        let s = try XCTUnwrap(NahjLiveBuild.state(bundle: try bundle([
            a("a", risk: "low", at: "2026-12-07T11:30:00Z"),
            a("b", risk: "critical", at: "2026-12-07T09:00:00.500Z"),
            a("c", risk: "medium", at: "2026-12-07T10:00:00Z")]), arabic: false, now: now))
        XCTAssertEqual(s.pending, 3)
        XCTAssertEqual(s.risk, 3)
        XCTAssertEqual(s.since, NahjLiveBuild.parse("2026-12-07T09:00:00.500Z"))
        XCTAssertFalse(s.arabic)
    }

    func testAnUnreadableOrFutureTimeShowsNoTimer() throws {
        let s = try XCTUnwrap(NahjLiveBuild.state(bundle: try bundle([a("a", risk: "high", at: "not a time"), a("b", risk: "high", at: "2027-01-01T00:00:00Z")]), arabic: true, now: now))
        XCTAssertNil(s.since)
        XCTAssertEqual(s.pending, 2)
    }

    func testTheStateCarriesNoCaseOrContactText() throws {
        let s = try XCTUnwrap(NahjLiveBuild.state(bundle: try bundle([a("a", risk: "high", at: "2026-12-07T10:00:00Z")]), arabic: true, now: now))
        let json = String(data: try JSONEncoder().encode(s), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("خالد") || json.contains("إرسال") || json.contains("appr"))
        XCTAssertEqual(NahjLiveRules.riskRank("HIGH"), 2)
        XCTAssertEqual(NahjLiveRules.riskRank("unknown"), 0)
    }

    func testMenuBarWordsAndTokenReportCarryNoCase() {
        let state = NahjLiveState(pending: 3, since: nil, risk: 3, arabic: true)
        XCTAssertEqual(NahjLiveMenu.label(state), "3")
        XCTAssertNil(NahjLiveMenu.label(NahjLiveState(pending: 0, since: nil, risk: 0, arabic: true)))
        XCTAssertNil(NahjLiveMenu.label(nil))
        XCTAssertEqual(NahjLiveMenu.label(NahjLiveState(pending: 140, since: nil, risk: 0, arabic: true)), "99+")
        XCTAssertEqual(NahjLiveMenu.headline(state, arabic: true), "3 طلبات اعتماد تنتظرك")
        XCTAssertEqual(NahjLiveMenu.headline(nil, arabic: false), "No approval is waiting")
        XCTAssertEqual(NahjLiveMenu.risk(3, arabic: true), "أعلاها حرج")
        XCTAssertEqual(NahjLiveMenu.hex(Data([0x00, 0xAB])), "00ab")
        XCTAssertEqual(Set(NahjLiveMenu.tokenBody(token: "ab", arabic: false, end: false).keys), ["token", "arabic"])
        XCTAssertEqual(NahjLiveMenu.tokenBody(token: "ab", arabic: true, end: true)["end"] as? Bool, true)
    }
}
