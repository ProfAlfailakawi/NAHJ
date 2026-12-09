import XCTest
@testable import NativeKit
@testable import NahjLogic

/// Shortcuts, the approvals widget and the Focus filter: opening only, never deciding; nothing of a case leaves the app.
final class NahjShortcutsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func approvals(_ json: String) throws -> [NApproval] {
        try KitAPI.decode([NApproval].self, from: Data(json.utf8))
    }

    func testRefsAreMostUrgentFirstAndCarryNoCaseTitle() throws {
        let list = try approvals(#"""
        [{"id":"a1","workTitle":"عقد السيد فلان","actionName":"إرسال رد","riskLevel":"low","requestedAt":"2027-01-15T07:00:00Z"},
         {"id":"a2","workTitle":"x","actionName":"استرداد","riskLevel":"high","requestedAt":"2027-01-15T06:00:00Z"},
         {"id":"a3","workTitle":"y","actionName":"","riskLevel":"high","requestedAt":"2027-01-15T05:00:00Z"},
         {"id":"../evil","workTitle":"z","actionName":"x","riskLevel":"critical"}]
        """#)
        let refs = NahjBriefingBuild.approvalRefs(list, now: now)
        XCTAssertEqual(refs.map(\.id), ["evil", "a3", "a2", "a1"], "critical, then high oldest first, then low; ids cleaned")
        XCTAssertEqual(refs.map(\.risk), [3, 2, 2, 0])
        let encoded = String(decoding: try JSONEncoder().encode(refs), as: UTF8.self)
        XCTAssertFalse(encoded.contains("فلان"), "the case title never leaves the app")
        XCTAssertEqual(NahjApprovalWords.kind(refs[1], arabic: true), "طلب اعتماد")
    }

    func testBriefingFromAnOlderBuildHasNoApprovals() throws {
        let old = #"{"account":"a","role":"admin","updatedAt":0,"headline":"h","detail":"","primary":1,"primaryLabel":"","secondary":0,"secondaryLabel":"","destination":"today","arabic":true}"#
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        XCTAssertEqual(try d.decode(NahjBriefing.self, from: Data(old.utf8)).approvals, [])
    }

    func testApprovalLinkRoundTripsThroughTheWidgetURL() {
        let url = NahjLink.url(NahjApprovalLink.destination("appr_7"))
        let dest = NahjLink.destination(from: url)
        XCTAssertEqual(dest, "approval:appr_7")
        XCTAssertEqual(dest.flatMap(NahjApprovalLink.approvalID(fromDestination:)), "appr_7")
        XCTAssertNil(NahjApprovalLink.approvalID(fromDestination: "today"))
        XCTAssertNil(NahjApprovalLink.approvalID(fromDestination: "approval:"))
        // The app opens it as the approval sheet on «اليوم» (the same target as a Spotlight result).
        XCTAssertEqual(NahjSpot.target(forUID: NahjSpot.prefix + "approval:" + "appr_7"), NahjSpotTarget(destination: "today", approval: "appr_7"))
    }

    func testSectionsOpenOnlyWhatTheDockHas() {
        XCTAssertEqual(NahjSection.work.resolved(among: ["today", "learn", "work"]), "work")
        XCTAssertEqual(NahjSection.audit.resolved(among: ["today", "learn", "work"]), "today", "a section the role lacks falls back to «اليوم»")
        XCTAssertEqual(NahjSection.audit.resolved(among: ["work"]), "work")
        XCTAssertNil(NahjSection.today.resolved(among: []))
        for s in NahjSection.allCases { XCTAssertFalse(s.title(arabic: true).isEmpty); XCTAssertFalse(s.title(arabic: false).isEmpty) }
    }

    func testWidgetPagesWrapAndSlice() {
        XCTAssertEqual(NahjApprovalsPage.pages(count: 5, perPage: 2), 3)
        XCTAssertEqual(NahjApprovalsPage.step(2, by: 1, count: 5, perPage: 2), 0)
        XCTAssertEqual(NahjApprovalsPage.step(0, by: -1, count: 5, perPage: 2), 2)
        XCTAssertEqual(NahjApprovalsPage.step(3, by: 1, count: 0, perPage: 2), 0)
        XCTAssertEqual(NahjApprovalsPage.slice([1, 2, 3, 4, 5], page: 2, perPage: 2), [5])
        XCTAssertEqual(NahjApprovalsPage.slice([1, 2, 3], page: 9, perPage: 2), [3], "a stale page shows the last one")
        XCTAssertEqual(NahjApprovalsPage.slice([Int](), page: 0, perPage: 2), [])
    }

    func testWordsAndAges() {
        XCTAssertEqual(NahjApprovalWords.waiting(2, arabic: true), "طلبان ينتظرانك")
        XCTAssertEqual(NahjApprovalWords.waiting(0, arabic: false), "Nothing waits for you")
        XCTAssertEqual(NahjApprovalWords.age(since: now.addingTimeInterval(-3 * 3600), now: now, arabic: true), "منذ 3 س")
        XCTAssertEqual(NahjApprovalWords.age(since: now.addingTimeInterval(-90), now: now, arabic: false), "1m ago")
        XCTAssertNil(NahjApprovalWords.age(since: now.addingTimeInterval(60), now: now, arabic: true))
        XCTAssertEqual(NahjApprovalWords.risk(3, arabic: true), "حرجة")
    }

    func testFocusStateDefaultsToShowing() throws {
        XCTAssertTrue(NahjFocusState.normal.showApprovals)
        let hidden = try JSONDecoder().decode(NahjFocusState.self, from: JSONEncoder().encode(NahjFocusState(showApprovals: false)))
        XCTAssertFalse(hidden.showApprovals)
    }
}
