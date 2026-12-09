import XCTest
@testable import NahjLogic

/// Universal Links and the page reopened at launch: only the shapes the site file lists, never a decision.
final class NahjWebLinkTests: XCTestCase {
    private func t(_ s: String) -> NahjWebLink.Target? { NahjWebLink.target(for: URL(string: s)) }

    func testWorkspaceAndApprovalLinksOpenTheApp() {
        XCTAssertEqual(t("https://nahj-os.web.app/app"), .workspace)
        XCTAssertEqual(t("https://nahj-os.web.app/app/"), .workspace)
        XCTAssertEqual(t("https://nahj-os.web.app/app#learn"), .section(.learn))
        XCTAssertEqual(t("https://nahj-os.web.app/#approval=appr_12-a"), .approval("appr_12-a"))
        XCTAssertEqual(t("https://NAHJ-OS.web.app/app#approval=a1"), .approval("a1"))
    }

    func testEverythingElseStaysInTheBrowser() {
        XCTAssertNil(t("https://nahj-os.web.app/"))
        XCTAssertNil(t("https://nahj-os.web.app/#sectors"), "landing anchors are the site's own")
        XCTAssertNil(t("https://nahj-os.web.app/pricing"))
        XCTAssertNil(t("https://nahj-os.web.app/try/clinic"))
        XCTAssertNil(t("https://nahj-os.web.app/application"))
        XCTAssertNil(t("http://nahj-os.web.app/app"))
        XCTAssertNil(t("https://evil.example/app"))
        XCTAssertNil(t("https://nahj-os.web.app:8443/app"))
        XCTAssertNil(t("https://nahj-os.web.app/#approval="))
        XCTAssertNil(t("https://nahj-os.web.app/#approval=../x"))
        XCTAssertNil(t("https://nahj-os.web.app/#approval=%D8%A7"), "ids are ASCII")
        XCTAssertNil(NahjWebLink.target(for: nil))
    }

    func testOnlyRealPagesAreReopenedAtLaunch() {
        XCTAssertTrue(NahjRestore.allowed(path: "/app"))
        XCTAssertTrue(NahjRestore.allowed(path: "/pricing"))
        XCTAssertFalse(NahjRestore.allowed(path: "/"))
        XCTAssertFalse(NahjRestore.allowed(path: ""))
        XCTAssertFalse(NahjRestore.allowed(path: "/api/auth/me"))
        XCTAssertFalse(NahjRestore.allowed(path: "/api"))
        XCTAssertFalse(NahjRestore.allowed(path: "/try/clinic"))
        XCTAssertFalse(NahjRestore.allowed(path: "/updating.html"))
        XCTAssertFalse(NahjRestore.allowed(path: "/manual.pdf"))
        XCTAssertFalse(NahjRestore.allowed(path: "/.well-known/apple-app-site-association"))
        XCTAssertTrue(NahjRestore.allowed(path: "/apiary"), "a prefix of a word is not the API")
    }
}
