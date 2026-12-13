import XCTest
@testable import WatchLogic

/// What must never reach NAHJ's wrist, scanned over every shipped file of the watch app, its widgets, the shared kit and the
/// iPhone's sender. The kit's scan (`WatchGuard`, one file shared with the kit's own tests) covers money, grades and ranks,
/// speech and played sound, loud effects, the network and other haptic engines. NAHJ's own scan below adds who asked, the
/// action's wording, contacts, addresses and phone numbers. Comments are stripped first: they may say what is never sent.
final class NahjWatchGuardTests: XCTestCase {
    private let apple: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private var link: URL { apple.appendingPathComponent("ios/App/App/NahjWatchLink.swift") }
    private var roots: [URL] { [apple.appendingPathComponent("watch"), apple.appendingPathComponent("WatchKit/Sources"), link] }

    static let forbidden = #"(?i)requestedBy|actionName|reasonCode|contact|customer|clientName|\baddress|phone ?number|\bmobile\b|\bemail|العميل|العنوان|الجوال|رقم الهاتف|البريد"#

    static func nahjViolations(in code: String) -> [String] {
        var out: [String] = []
        var search = code.startIndex..<code.endIndex
        while let r = code.range(of: forbidden, options: .regularExpression, range: search) {
            out.append(String(code[r])); search = r.upperBound..<code.endIndex
        }
        return out
    }

    func testTheShippedWatchFilesAreFound() throws {
        let names = try WatchGuard.swiftFiles(under: roots).map(\.lastPathComponent)
        for expected in ["NahjWatchApp.swift", "NahjWristViews.swift", "NahjWristEngine.swift", "NahjWatchWidgets.swift", "NahjWrist.swift",
                         "NahjWristCues.swift", "NahjWristText.swift", "WatchKitSnapshot.swift", "NahjWatchLink.swift"] {
            XCTAssertTrue(names.contains(expected), "\(expected) is scanned")
        }
    }

    func testNoMoneyGradesSpeechLoudEffectsOrNetworkOnTheWrist() throws {
        XCTAssertEqual(try WatchGuard.violations(under: roots), [])
    }

    func testOnlyTheKitsOneFunctionTapsTheWrist() throws {
        XCTAssertEqual(try WatchGuard.deviceCallSites(under: roots), ["WatchKitHapticPlayer.swift": 1])
    }

    func testTheScannerCatchesWhatItIsFor() {
        XCTAssertFalse(Self.nahjViolations(in: "Text(a.requestedBy)").isEmpty)
        XCTAssertFalse(Self.nahjViolations(in: "let who = contactName").isEmpty)
        XCTAssertFalse(Self.nahjViolations(in: #"Text("العميل")"#).isEmpty)
        XCTAssertTrue(Self.nahjViolations(in: WatchGuard.strippingComments("Text(kind) // never the contact")).isEmpty)
    }

    /// The watch's own files never name who asked, the action's wording, a contact, an address or a phone number.
    func testNoPersonContactOrWordingInTheWatchFiles() throws {
        var found: [String] = []
        let files = try WatchGuard.swiftFiles(under: [apple.appendingPathComponent("watch")])
        XCTAssertGreaterThanOrEqual(files.count, 9)
        for f in files {
            let v = Self.nahjViolations(in: try WatchGuard.code(of: f))
            if !v.isEmpty { found.append("\(f.lastPathComponent): \(v)") }
        }
        XCTAssertEqual(found, [])
    }

    /// The iPhone's sender reads who asked and the action only to reduce them (mine or not, the closed kind); what it keeps
    /// and sends has no case title, no contact, no account secret and no free text.
    func testTheSenderKeepsNoTitleContactOrSecret() throws {
        let code = try WatchGuard.code(of: link)
        for word in ["cookie", "password", "token", "Cookie", ".title", "contactName", "progressNote", "lastMessage", "summary"] {
            XCTAssertFalse(code.contains(word), "NahjWatchLink never touches \(word)")
        }
        let stored = try XCTUnwrap(code.range(of: "private struct Stored"))
        let end = try XCTUnwrap(code.range(of: "private init()", range: stored.upperBound..<code.endIndex))
        let fields = String(code[stored.upperBound..<end.lowerBound])
        for word in ["actionName", "requestedBy", "reasonCode", "title", "name"] {
            XCTAssertFalse(fields.contains(word), "the stored reading has no \(word)")
        }
    }

    /// The watch decides nothing: no approve, reject, stop or resume call anywhere in its files.
    func testTheWatchDecidesNothing() throws {
        for f in try WatchGuard.swiftFiles(under: [apple.appendingPathComponent("watch")]) {
            let code = try WatchGuard.code(of: f)
            for word in ["approve(", "reject(", "decide(", "resume(", "/api/"] {
                XCTAssertFalse(code.contains(word), "\(f.lastPathComponent) calls \(word)")
            }
        }
    }

    /// No extended runtime session and no background mode: the watch only shows what the iPhone sent.
    func testNoExtendedRuntimeSessionIsDeclared() throws {
        let plist = try String(contentsOf: apple.appendingPathComponent("watch/App/Info.plist"), encoding: .utf8)
        XCTAssertFalse(plist.contains("WKBackgroundModes"))
        let engine = try WatchGuard.code(of: apple.appendingPathComponent("watch/App/NahjWristEngine.swift"))
        XCTAssertFalse(engine.contains("WKExtendedRuntimeSession"))
    }

    /// `NativeCoreTests/WatchGuard.swift` is a copy of the kit's file: they must not drift apart.
    func testTheGuardIsTheKitsOwnFile() throws {
        let kit = try Data(contentsOf: apple.appendingPathComponent("WatchKit/Tests/WatchKitTests/WatchGuard.swift"))
        let here = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("WatchGuard.swift"))
        XCTAssertEqual(kit, here)
    }

    /// Every line the wrist can show, in both languages, is free of what the guards forbid.
    func testEveryWristLineIsClean() {
        for arabic in [true, false] {
            let lines = NahjWristText.everyLine(arabic: arabic)
            XCTAssertGreaterThan(lines.count, 40)
            for line in lines {
                XCTAssertTrue(Self.nahjViolations(in: line).isEmpty, line)
                XCTAssertNil(line.range(of: WatchGuard.forbidden[0].1, options: .regularExpression), line)
                XCTAssertNil(line.range(of: WatchGuard.forbidden[1].1, options: .regularExpression), line)
                XCTAssertNil(line.range(of: "[٠-٩]", options: .regularExpression), "Latin digits only: \(line)")
            }
        }
    }
}
