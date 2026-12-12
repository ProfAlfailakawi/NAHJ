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
    private func a(_ id: String, risk: String, at: String, status: String = "pending", role: String = "manager") -> String {
        #"{"id":"\#(id)","workTitle":"قضية خالد السرية","actionName":"إرسال رد للعميل","status":"\#(status)","riskLevel":"\#(risk)","requestedAt":"\#(at)","requiredRole":"\#(role)"}"#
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

    /// The seed's «اليوم، 10:28 ص» is display text, not a time: it never reaches a Lock Screen.
    func testOnlyReadableTimesCount() throws {
        XCTAssertNil(NahjLiveBuild.state(bundle: try bundle([a("seed", risk: "high", at: "اليوم، 10:28 ص")]), arabic: true, now: now))
        let s = try XCTUnwrap(NahjLiveBuild.state(bundle: try bundle([a("a", risk: "high", at: "not a time"), a("b", risk: "high", at: "2027-01-01T00:00:00Z")]), arabic: true, now: now))
        XCTAssertNil(s.since, "a future time shows no timer")
        XCTAssertEqual(s.pending, 1)
    }

    func testEachRoleCountsWhatItMayDecide() throws {
        let b = try bundle([
            a("m", risk: "medium", at: "2026-12-07T10:00:00Z", role: "manager"),
            a("o", risk: "critical", at: "2026-12-07T11:00:00Z", role: "owner")])
        XCTAssertEqual(NahjLiveBuild.state(bundle: b, arabic: true, now: now, role: "admin")?.pending, 2)
        let mine = try XCTUnwrap(NahjLiveBuild.state(bundle: b, arabic: true, now: now, role: "manager"))
        XCTAssertEqual([mine.pending, mine.risk], [1, 1])
        XCTAssertEqual(mine.top, "m")
        XCTAssertNil(NahjLiveBuild.state(bundle: b, arabic: true, now: now, role: "operator"))
    }

    /// What a person raised themselves is not «waiting on you»: the server leaves it out of the count, and so does the app.
    func testWhatThePersonRaisedThemselvesIsNotCounted() throws {
        func raised(_ id: String, by: String, risk: String) -> String {
            #"{"id":"\#(id)","status":"pending","riskLevel":"\#(risk)","requestedAt":"2026-12-07T10:00:00Z","requiredRole":"manager","requestedBy":"\#(by)"}"#
        }
        let b = try bundle([raised("mine", by: "acc_me", risk: "critical"), raised("theirs", by: "acc_other", risk: "medium")])
        XCTAssertEqual(NahjLiveBuild.state(bundle: b, arabic: true, now: now, role: "manager")?.pending, 2, "no account: nothing is left out")
        let mine = try XCTUnwrap(NahjLiveBuild.state(bundle: b, arabic: true, now: now, role: "manager", account: "acc_me"))
        XCTAssertEqual([mine.pending, mine.risk], [1, 1])
        XCTAssertEqual(mine.top, "theirs")
        XCTAssertNil(NahjLiveBuild.state(bundle: try bundle([raised("mine", by: "acc_me", risk: "high")]), arabic: true, now: now, role: "manager", account: "acc_me"))
        XCTAssertEqual(NahjLiveBuild.state(bundle: b, arabic: true, now: now, role: "admin", account: "acc_third")?.pending, 2)
        XCTAssertNil(NahjLiveBuild.newest(bundle: try bundle([raised("mine", by: "acc_me", risk: "high")]), role: "manager", account: "acc_me"))
    }

    func testASwipedCardReturnsOnlyForANewerRequest() {
        let swiped = now
        XCTAssertFalse(NahjLiveRules.staysHidden(newest: now, dismissedAt: nil))
        XCTAssertTrue(NahjLiveRules.staysHidden(newest: swiped.addingTimeInterval(-60), dismissedAt: swiped))
        XCTAssertTrue(NahjLiveRules.staysHidden(newest: nil, dismissedAt: swiped))
        XCTAssertFalse(NahjLiveRules.staysHidden(newest: swiped.addingTimeInterval(60), dismissedAt: swiped))
    }

    func testTheStateCarriesNoCaseOrContactText() throws {
        let s = try XCTUnwrap(NahjLiveBuild.state(bundle: try bundle([a("a", risk: "high", at: "2026-12-07T10:00:00Z")]), arabic: true, now: now))
        let json = String(data: try JSONEncoder().encode(s), encoding: .utf8) ?? ""
        XCTAssertFalse(json.contains("خالد") || json.contains("إرسال") || json.contains("للعميل"))
        XCTAssertEqual(NahjLiveRules.riskRank("HIGH"), 2)
        XCTAssertEqual(NahjLiveRules.riskRank("unknown"), 0)
    }

    func testMenuBarWordsCarryNoCase() {
        let state = NahjLiveState(pending: 3, since: nil, risk: 3, arabic: true)
        XCTAssertEqual(NahjLiveMenu.label(state), "3")
        XCTAssertNil(NahjLiveMenu.label(NahjLiveState(pending: 0, since: nil, risk: 0, arabic: true)))
        XCTAssertNil(NahjLiveMenu.label(nil))
        XCTAssertEqual(NahjLiveMenu.label(NahjLiveState(pending: 140, since: nil, risk: 0, arabic: true)), "99+")
        XCTAssertEqual(NahjLiveMenu.headline(state, arabic: true), "3 طلبات اعتماد تنتظرك")
        XCTAssertEqual(NahjLiveMenu.headline(nil, arabic: false), "No approval is waiting")
        XCTAssertEqual(NahjLiveMenu.risk(3, arabic: true), "أعلاها حرج")
    }
}

/// The two languages against one file: the server test writes and asserts it (server/liveApprovals.test.ts), this decodes it.
final class NahjLiveContractTests: XCTestCase {
    private struct Contract: Decodable {
        struct Aps: Decodable {
            var event: String
            var contentState: NahjLiveState
            var attributesType: String?
            var inputPushToken: Int?
            enum CodingKeys: String, CodingKey { case event, contentState = "content-state", attributesType = "attributes-type", inputPushToken = "input-push-token" }
        }
        struct Kind: Decodable { var action: String; var reason: String; var kind: String }
        var staleAfter: Double
        var now: Double
        var update: Aps
        var start: Aps
        var end: Aps
        var kinds: [Kind]
    }

    func testTheServersPayloadsDecodeIntoTheAppsState() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("nahj-live-contract.json")
        // ActivityKit decodes a push with the default strategies: a Date is seconds since 2001.
        let c = try JSONDecoder().decode(Contract.self, from: Data(contentsOf: url))
        XCTAssertEqual(c.staleAfter, NahjLiveRules.staleAfter)
        XCTAssertEqual(c.update.contentState.since?.timeIntervalSince1970, c.now - 3600)
        XCTAssertEqual(c.update.contentState.kind, "money")
        XCTAssertEqual(c.update.contentState.top, "a")
        XCTAssertEqual(c.start.attributesType, "NahjLiveAttributes")
        XCTAssertEqual(c.start.inputPushToken, 1, "a remotely started card must be given an update token")
        XCTAssertNil(c.update.inputPushToken)
        XCTAssertEqual(c.end.event, "end")
        XCTAssertEqual(c.end.contentState.pending, 0)
        for k in c.kinds { XCTAssertEqual(NahjLiveRules.kind(action: k.action, reason: k.reason), k.kind, k.action) }
    }

    func testReviewLinks() {
        XCTAssertEqual(NahjLink.reviewTarget(NahjLink.review("appr_mcp_1")), "appr_mcp_1")
        XCTAssertTrue(NahjLink.isReview(NahjLink.review(nil)))
        XCTAssertNil(NahjLink.reviewTarget(NahjLink.review(nil)))
        XCTAssertNil(NahjLink.reviewTarget(URL(string: "nahj://review/..%2Fx")!))
        XCTAssertFalse(NahjLink.isReview(NahjLink.url("today")))
    }
}
