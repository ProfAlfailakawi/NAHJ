import XCTest
@testable import NativeKit
@testable import NahjLogic

/// The widget's reading, Spotlight entries, Handoff, notification buttons and Latin digits: the rules that leave the app's own screens.
final class NahjCompanionTests: XCTestCase {

    private func bundle(approvals: Int = 0, conflicts: Int = 0, work: Int = 0, done: Int = 0) throws -> NTodayBundle {
        func a(_ i: Int) -> String { #"{"id":"appr_\#(i)","workTitle":"طلب \#(i)","actionName":"إرسال رد","status":"pending","riskLevel":"high"}"# }
        func p(_ i: Int) -> String { #"{"id":"p\#(i)","type":"conflict","status":"pending"}"# }
        func w(_ i: Int, _ state: String) -> String { #"{"id":"wi_\#(i)","code":"C-\#(i)","title":"حالة","contactName":"عميل \#(i)","skillName":"مهارة","state":"\#(state)"}"# }
        let works = (0..<work).map { w($0, "running") } + (0..<done).map { w(100 + $0, "completed") }
        let json = #"{"today":{},"approvals":[\#((0..<approvals).map(a).joined(separator: ","))],"proposals":[\#((0..<conflicts).map(p).joined(separator: ","))],"work":[\#(works.joined(separator: ","))]}"#
        return try KitAPI.decode(NTodayBundle.self, from: Data(json.utf8))
    }

    // MARK: Widget reading

    func testBriefingCountsWhatNeedsYouAndWhatIsInMotion() throws {
        let b = try XCTUnwrap(NahjBriefingBuild.make(bundle: bundle(approvals: 2, conflicts: 1, work: 3, done: 4), account: "acc1", role: "admin", arabic: true))
        XCTAssertEqual(b.primary, 3)
        XCTAssertEqual(b.secondary, 3, "completed cases are not «in progress»")
        XCTAssertEqual(b.headline, "3 طلبات تنتظرك")
        XCTAssertEqual(b.destination, "today")
        XCTAssertTrue(b.arabic)
    }

    func testBriefingEnglishAndQuietDay() throws {
        let busy = try XCTUnwrap(NahjBriefingBuild.make(bundle: bundle(approvals: 1), account: "a", role: nil, arabic: false))
        XCTAssertEqual(busy.headline, "1 request needs you")
        let quiet = try XCTUnwrap(NahjBriefingBuild.make(bundle: bundle(), account: "a", role: "viewer", arabic: false))
        XCTAssertEqual(quiet.headline, "Nothing needs you now")
        XCTAssertEqual(quiet.destination, "work", "nothing waiting: the widget opens the cases")
        XCTAssertEqual(quiet.detail, "No cases in progress")
    }

    func testBriefingArabicPluralsUseLatinDigits() {
        XCTAssertEqual(NahjBriefingBuild.requests(1, arabic: true), "طلب واحد ينتظرك")
        XCTAssertEqual(NahjBriefingBuild.requests(2, arabic: true), "طلبان ينتظرانك")
        XCTAssertEqual(NahjBriefingBuild.requests(11, arabic: true), "11 طلبًا ينتظرك")
        XCTAssertFalse(NahjBriefingBuild.inProgress(7, arabic: true).contains(where: { "٠١٢٣٤٥٦٧٨٩".contains($0) }))
    }

    func testNoPersonNoBriefing() throws {
        XCTAssertNil(NahjBriefingBuild.make(bundle: try bundle(), account: nil, role: nil, arabic: true))
        XCTAssertNil(NahjBriefingBuild.make(bundle: try bundle(), account: "", role: nil, arabic: true))
    }

    func testBriefingNeverCarriesNamesOfCustomersOrWork() throws {
        let b = try XCTUnwrap(NahjBriefingBuild.make(bundle: bundle(approvals: 1, work: 1), account: "a", role: "admin", arabic: true))
        let json = String(decoding: try JSONEncoder().encode(b), as: UTF8.self)
        XCTAssertFalse(json.contains("عميل"))
        XCTAssertFalse(json.contains("طلب 0"))
    }

    func testBriefingRoundTripsAndToleratesOldAndNewShapes() throws {
        let b = try XCTUnwrap(NahjBriefingBuild.make(bundle: bundle(approvals: 1), account: "a", role: "admin", arabic: true, now: Date(timeIntervalSince1970: 1000)))
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        XCTAssertEqual(try d.decode(NahjBriefing.self, from: e.encode(b)), b)
        // An older app's reading without `arabic`, and a newer one with an unknown field.
        let old = try d.decode(NahjBriefing.self, from: Data(#"{"account":"x","headline":"h","extra":1}"#.utf8))
        XCTAssertEqual(old.headline, "h"); XCTAssertTrue(old.arabic); XCTAssertEqual(old.primary, 0)
    }

    func testLinkRoundTripsAndRefusesOtherShapes() throws {
        XCTAssertEqual(NahjLink.destination(from: NahjLink.url("today")), "today")
        XCTAssertEqual(NahjLink.destination(from: NahjLink.url("a/b:c?d")), "a/b:c?d")
        XCTAssertNil(NahjLink.destination(from: URL(string: "https://nahj-os.web.app/open/today")!))
        XCTAssertNil(NahjLink.destination(from: URL(string: "nahj://other/today")!))
        XCTAssertNil(NahjLink.allowed("billing", among: ["today", "work"]))
        XCTAssertEqual(NahjLink.allowed("work", among: ["today", "work"]), "work")
    }

    // MARK: Spotlight

    func testSpotlightHoldsOnlyPendingApprovalsAndCasesInMotion() throws {
        let items = NahjSpot.items(from: try bundle(approvals: 2, work: 2, done: 3), arabic: true)
        XCTAssertEqual(items.count, 4)
        XCTAssertTrue(items.allSatisfy { $0.uid.hasPrefix("nahj:") })
        XCTAssertEqual(items.filter { $0.uid.hasPrefix("nahj:approval:") }.count, 2)
        XCTAssertFalse(items.contains { $0.uid.contains("wi_100") }, "a completed case is not indexed")
    }

    func testSpotlightNeverCarriesAContactNameOrCaseTitle() throws {
        let items = NahjSpot.items(from: try bundle(approvals: 2, work: 2), arabic: true)
        for i in items {
            let all = ([i.title, i.detail] + i.keywords).joined(separator: " ")
            XCTAssertFalse(all.contains("عميل"), "a contact's name must not reach Spotlight")
            XCTAssertFalse(all.contains("حالة"), "a case title must not reach Spotlight")
            XCTAssertFalse(all.contains("طلب 0"), "an approval's case title must not reach Spotlight")
        }
    }

    func testSpotlightTargetsAreClosedAndCleaned() {
        XCTAssertEqual(NahjSpot.target(forUID: "nahj:approval:appr_01"), NahjSpotTarget(destination: "today", approval: "appr_01"))
        XCTAssertEqual(NahjSpot.target(forUID: "nahj:work:wi_9"), NahjSpotTarget(destination: "work", approval: nil))
        XCTAssertNil(NahjSpot.target(forUID: "shell:today"), "the shell's own entries are not ours")
        XCTAssertNil(NahjSpot.target(forUID: "nahj:approval:"))
        XCTAssertNil(NahjSpot.target(forUID: "nahj:billing:1"))
        // An id with path tricks keeps only the safe characters.
        XCTAssertEqual(NahjSpot.target(forUID: "nahj:approval:../x?y")?.approval, "x" + "y")
    }

    // MARK: Handoff

    func testHandoffAddressIsLettersOnly() {
        let base = URL(string: "https://nahj-os.web.app")!
        XCTAssertEqual(NahjHandoff.webURL(for: "today", base: base)?.absoluteString, "https://nahj-os.web.app/#today")
        XCTAssertNil(NahjHandoff.webURL(for: "approval=1", base: base))
        XCTAssertNil(NahjHandoff.webURL(for: "", base: base))
        XCTAssertNil(NahjHandoff.webURL(for: "../x", base: base))
        XCTAssertEqual(NahjHandoff.activityType, "com.dralfailakawi.nahj.section")
    }

    // MARK: Notification buttons

    func testNotificationButtonsOnlyOpenNeverDecide() {
        for arabic in [true, false] {
            let cats = NahjNotify.categories(arabic: arabic)
            XCTAssertEqual(cats.map(\.id), ["NAHJ_APPROVAL", "NAHJ_GENERAL"])
            let ids = cats[0].actions.map(\.id)
            XCTAssertEqual(ids, ["review", "today"])
            XCTAssertFalse(ids.contains("approve") || ids.contains("reject"))
            XCTAssertTrue(cats[0].actions.allSatisfy { !$0.title.isEmpty })
            XCTAssertTrue(cats[1].actions.isEmpty, "a general push carries no buttons")
        }
    }

    /// Locked, the Lock Screen shows only a generic line: never the work's title, the action or a number.
    func testLockedPlaceholderIsGeneric() {
        for arabic in [true, false] {
            for c in NahjNotify.categories(arabic: arabic) {
                XCTAssertFalse(c.lockedPlaceholder.isEmpty)
                XCTAssertFalse(c.lockedPlaceholder.contains(where: \.isNumber))
                XCTAssertFalse(c.lockedPlaceholder.contains("—"))
            }
        }
    }

    // MARK: Latin digits

    func testLocaleUsesLatinDigits() {
        let ar = KitConfig.locale(english: false)
        XCTAssertEqual(ar.numberingSystem.identifier, "latn")
        XCTAssertTrue(ar.identifier.hasPrefix("ar"))
        let f = NumberFormatter(); f.locale = ar
        XCTAssertEqual(f.string(from: 1234)?.filter(\.isNumber), "1234")
        XCTAssertEqual(KitConfig.locale(english: true).identifier, "en")
    }

    func testRelativeDatesUseLatinDigits() {
        let f = RelativeDateTimeFormatter()
        f.locale = KitConfig.locale(english: false); f.unitsStyle = .short
        let s = f.localizedString(for: Date().addingTimeInterval(-5 * 3600), relativeTo: Date())
        XCTAssertFalse(s.contains(where: { "٠١٢٣٤٥٦٧٨٩".contains($0) }), s)
        XCTAssertTrue(s.contains("5"), s)
    }

    // MARK: The river (the page's WorkRiver)

    func testRiverPutsATakenOverCaseOnTheBankAndCountsTheRest() throws {
        func w(_ id: String, _ state: String, _ mode: String) -> String { #"{"id":"\#(id)","code":"C-\#(id)","state":"\#(state)","assignedMode":"\#(mode)"}"# }
        let json = #"{"workItems":[\#([w("1", "queued", "ai"), w("2", "queued", "ai"), w("3", "queued", "ai"), w("4", "waiting_approval", "human_takeover"), w("5", "executing", "ai")].joined(separator: ","))]}"#
        let items = try KitAPI.decode(NWorkList.self, from: Data(json.utf8)).workItems
        let r = NWork.river(items, perChannel: 2)
        XCTAssertEqual(r.channels.map(\.state), ["queued", "collecting_data", "waiting_documents", "waiting_approval", "executing", "completed"])
        let queued = try XCTUnwrap(r.channels.first { $0.state == "queued" })
        XCTAssertEqual(queued.total, 3); XCTAssertEqual(queued.boats.count, 2); XCTAssertEqual(queued.hidden, 1)
        XCTAssertEqual(r.channels.first { $0.state == "waiting_approval" }?.total, 0, "a taken-over case is not afloat")
        XCTAssertEqual(r.bank.map(\.id), ["4"]); XCTAssertEqual(r.bankTotal, 1); XCTAssertEqual(r.bankHidden, 0)
    }

    func testRiverAddsTheEscalatedChannelOnlyWhenACaseIsThere() throws {
        let none = NWork.river([], perChannel: 6)
        XCTAssertFalse(none.channels.contains { $0.state == "escalated" })
        let esc = try KitAPI.decode(NWorkList.self, from: Data(#"{"workItems":[{"id":"e","state":"escalated"}]}"#.utf8)).workItems
        XCTAssertEqual(NWork.river(esc, perChannel: 6).channels.last?.state, "escalated")
        XCTAssertEqual(NWork.river(esc, perChannel: 0).channels.last?.boats.count, 1, "at least one boat shows")
    }
}
