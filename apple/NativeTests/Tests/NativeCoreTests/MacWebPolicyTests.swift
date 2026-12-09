import XCTest
@testable import MacPolicy

/// The Mac app's web view: what stays in the window, what leaves for the browser, what is dropped.
final class MacWebPolicyTests: XCTestCase {
    private func u(_ s: String) -> URL { URL(string: s)! }

    func testOnlyNahjStaysInTheMainFrame() {
        XCTAssertEqual(MacWebPolicy.decide(u("https://nahj-os.web.app/today"), isMainFrame: true), .allow)
        XCTAssertEqual(MacWebPolicy.decide(u("https://NAHJ-OS.web.app/"), isMainFrame: true), .allow)
        // No blanket Google / Firebase hosts: NAHJ signs in on its own server.
        XCTAssertEqual(MacWebPolicy.decide(u("https://accounts.google.com/o/oauth2"), isMainFrame: true), .external)
        XCTAssertEqual(MacWebPolicy.decide(u("https://nahj-a27a4.firebaseapp.com/__/auth"), isMainFrame: true), .external)
        XCTAssertEqual(MacWebPolicy.decide(u("https://nahj-os.web.app.evil.com/"), isMainFrame: true), .external)
        XCTAssertEqual(MacWebPolicy.decide(u("http://nahj-os.web.app/"), isMainFrame: true), .external)
    }

    func testSubFramesAreThePagesBusinessButNeverLocalFiles() {
        XCTAssertEqual(MacWebPolicy.decide(u("https://www.youtube.com/embed/x"), isMainFrame: false), .allow)
        XCTAssertEqual(MacWebPolicy.decide(u("file:///etc/passwd"), isMainFrame: false), .cancel)
        XCTAssertEqual(MacWebPolicy.decide(u("javascript:alert(1)"), isMainFrame: false), .cancel)
    }

    func testSchemes() {
        XCTAssertEqual(MacWebPolicy.decide(u("mailto:a@b.c"), isMainFrame: true), .external)
        XCTAssertEqual(MacWebPolicy.decide(u("tel:123"), isMainFrame: true), .external)
        XCTAssertEqual(MacWebPolicy.decide(u("file:///tmp/x"), isMainFrame: true), .cancel)
        XCTAssertEqual(MacWebPolicy.decide(u("someapp://x"), isMainFrame: true), .cancel)
        XCTAssertEqual(MacWebPolicy.decide(nil, isMainFrame: true), .cancel)
    }

    func testBlobAndBlankDocuments() {
        XCTAssertEqual(MacWebPolicy.decide(u("blob:https://nahj-os.web.app/1234"), isMainFrame: true), .allow)
        XCTAssertEqual(MacWebPolicy.decide(u("blob:https://evil.com/1234"), isMainFrame: true), .cancel)
        XCTAssertEqual(MacWebPolicy.decide(u("about:blank"), isMainFrame: true), .allow)
        XCTAssertEqual(MacWebPolicy.decide(u("about:config"), isMainFrame: true), .cancel)
        XCTAssertEqual(MacWebPolicy.decide(u("about:config"), isMainFrame: true, inPopup: true), .allow)
    }

    func testRestorableLastPage() {
        XCTAssertEqual(MacWebPolicy.restorable("https://nahj-os.web.app/work?x=1"), u("https://nahj-os.web.app/work?x=1"))
        XCTAssertNil(MacWebPolicy.restorable("https://nahj-os.web.app/"))
        XCTAssertNil(MacWebPolicy.restorable("https://evil.com/work"))
        XCTAssertNil(MacWebPolicy.restorable(nil))
    }

    func testPurchaseSectionsAreNeverListed() {
        XCTAssertTrue(MacWebPolicy.hiddenDestinations.isSuperset(of: ["billing", "owner", "partners"]))
    }

    func testDownloadFileNames() {
        XCTAssertEqual(MacWebPolicy.fileName("../../etc/report.pdf"), "report.pdf")
        XCTAssertEqual(MacWebPolicy.fileName("a\u{0}b.csv"), "ab.csv")
        XCTAssertEqual(MacWebPolicy.fileName(""), "nahj-download")
        XCTAssertEqual(MacWebPolicy.fileName("..."), "nahj-download")
        XCTAssertEqual(MacWebPolicy.fileName(String(repeating: "x", count: 300)).count, 120)
    }

    func testCommandNumbers() {
        let ids = ["today", "learn", "work"]
        XCTAssertEqual(MacWebPolicy.destination(at: 1, in: ids), "today")
        XCTAssertEqual(MacWebPolicy.destination(at: 3, in: ids), "work")
        XCTAssertNil(MacWebPolicy.destination(at: 4, in: ids))
        XCTAssertNil(MacWebPolicy.destination(at: 0, in: ids))
    }
}
