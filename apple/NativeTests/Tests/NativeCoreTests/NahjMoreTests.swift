import XCTest
@testable import NativeKit
@testable import NahjLogic

final class NahjMoreTests: XCTestCase {
    func testNJSONRoundTripsAndReadsLoosely() throws {
        let raw = #"{"skills":[{"id":"s1","name":"استقبال","autonomyLevel":5,"reliabilityScore":91.5,"killSwitchActive":false,"x":null}],"m":{"value":12.0,"basis":"b"}}"#
        let json = try JSONDecoder().decode(NJSON.self, from: Data(raw.utf8))
        let again = try JSONDecoder().decode(NJSON.self, from: try JSONEncoder().encode(json))
        XCTAssertEqual(json, again)
        let s = json["skills"].array[0]
        XCTAssertEqual(s["name"].string, "استقبال")
        XCTAssertEqual(s["autonomyLevel"].int, 5)
        XCTAssertEqual(s["killSwitchActive"].bool, false)
        XCTAssertEqual(json["m"].int, 12)                     // a measure reads as its value
        XCTAssertNil(json["missing"]["deeper"].string)         // a missing field is empty, never a crash
        XCTAssertTrue(json["skills"]["nope"].array.isEmpty)
    }

    func testTextPicksTheLanguage() throws {
        let j = try JSONDecoder().decode(NJSON.self, from: Data(#"{"name":"عربي","nameEn":"English"}"#.utf8))
        XCTAssertEqual(j.text("name", "nameEn", arabic: true), "عربي")
        XCTAssertEqual(j.text("name", "nameEn", arabic: false), "English")
        let onlyAr = try JSONDecoder().decode(NJSON.self, from: Data(#"{"name":"عربي"}"#.utf8))
        XCTAssertEqual(onlyAr.text("name", "nameEn", arabic: false), "عربي")
    }

    func testCacheRoundTripOfLooseJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = KitStore(namespace: "more", directory: dir); store.identity = "a"
        let value = NJSON.object(["audit": .object(["auditEvents": .array([.object(["action": .string("X"), "n": .number(2)])])])])
        store.save(value, key: "more.audit")
        XCTAssertEqual(store.load(NJSON.self, key: "more.audit")?.value, value)
    }

    func testWordsAndReason() {
        XCTAssertEqual(NMore.percent(91.55), "91.6%".replacingOccurrences(of: "91.6", with: NNumbers.plain((91.55 * 10).rounded() / 10)))
        XCTAssertEqual(NMore.percent(nil), "—")
        XCTAssertEqual(NMore.level(9), "L6")
        XCTAssertEqual(NMore.skillStatus("paused", arabic: false), "Paused")
        XCTAssertFalse(NMore.validReason("  a "))
        XCTAssertTrue(NMore.validReason(" سبب "))
        XCTAssertEqual(NMore.pauseBody(reason: "  خطأ في الرد ")["reason"] as? String, "خطأ في الرد")
        XCTAssertEqual(NMoreRead.control.parts.map(\.path), ["/api/governance", "/api/autopilot/status"])
    }
}
