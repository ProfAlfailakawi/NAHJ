import XCTest
@testable import NahjLogic

/// Phase 10 (apple/LiveActivityKit/BEAUTY.md): what NAHJ takes from the beauty kit, and what it refuses. NAHJ's cards are about
/// approvals, risk and an emergency stop, so no card celebrates; a season is one small symbol on calm cards only.
final class NahjLivePhase10Tests: XCTestCase {
    private let ramadan = Date(timeIntervalSince1970: 1_771_500_000)   // 19 Feb 2026, inside Ramadan 1447
    private let normalDay = Date(timeIntervalSince1970: 1_780_000_000) // 28 May 2026
    private let utc = TimeZone(identifier: "UTC")!

    private func face(_ m: NahjMoment, stage: String? = nil, risk: Int = 0, stale: Bool = false) -> NahjLiveFace {
        let state = NahjLiveState(pending: 2, since: nil, risk: risk, arabic: true, kind: nil, top: nil, moment: m.rawValue, n: 2, others: nil, stage: stage)
        return NahjLiveFace.make(state: state, now: ramadan, stale: stale)
    }

    func testRamadanShowsTheMoonOnACalmCard() {
        let v = NahjLiveBeauty.season(for: face(.training), now: ramadan, timeZone: utc)
        XCTAssertEqual(v?.symbol, "moon.stars.fill")
        XCTAssertEqual(NahjLiveBeauty.season(for: face(.request, stage: "approved"), now: ramadan, timeZone: utc)?.symbol, "moon.stars.fill")
    }

    func testOutsideRamadanThereIsNoSeason() {
        XCTAssertNil(NahjLiveBeauty.season(for: face(.training), now: normalDay, timeZone: utc))
    }

    func testApprovalsRiskAndEmergencyNeverCarryASeason() {
        for risk in 0...3 { XCTAssertNil(NahjLiveBeauty.season(for: face(.approvals, risk: risk), now: ramadan, timeZone: utc), "approvals risk \(risk)") }
        XCTAssertNil(NahjLiveBeauty.season(for: face(.emergency), now: ramadan, timeZone: utc))
        XCTAssertNil(NahjLiveBeauty.season(for: face(.emergency, stage: "resumed"), now: ramadan, timeZone: utc))
        XCTAssertNil(NahjLiveBeauty.season(for: face(.escalated), now: ramadan, timeZone: utc), "attention tone")
        XCTAssertNil(NahjLiveBeauty.season(for: face(.connector), now: ramadan, timeZone: utc), "attention tone")
        XCTAssertNil(NahjLiveBeauty.season(for: face(.request, stage: "rejected"), now: ramadan, timeZone: utc), "attention tone")
    }

    func testAnOldReadingNeverCarriesASeason() {
        XCTAssertNil(NahjLiveBeauty.season(for: face(.training, stale: true), now: ramadan, timeZone: utc))
    }

    func testTheSwitchOffMeansNoSeason() {
        XCTAssertNil(NahjLiveBeauty.season(for: face(.training), now: ramadan, enabled: false, timeZone: utc))
        XCTAssertTrue(NahjLiveBeauty.seasonsEnabled, "the shipped default is on; the flag is the one-line rollback")
    }

    func testASeasonChangesNoWords() {
        // The season is a symbol the view adds: the face's text, its order and its privacy vocabulary are untouched.
        let f = face(.training)
        _ = NahjLiveBeauty.season(for: f, now: ramadan, timeZone: utc)
        XCTAssertEqual(f, face(.training))
        XCTAssertFalse(NahjLiveFace.vocabulary(arabic: true).contains { $0.contains("رمضان") || $0.lowercased().contains("ramadan") })
    }

    /// Charter 4.4 names four endings and none is a NAHJ moment: no shipped NAHJ source may wire a celebration.
    func testNoNahjSourceWiresACelebration() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let roots = ["ios/App/Shared", "ios/App/NahjWidgets", "ios/App/App/Screens"]
        var scanned = 0
        for root in roots {
            let dir = app.appendingPathComponent(root)
            let files = try FileManager.default.subpathsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }
            for file in files {
                let text = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
                scanned += 1
                for banned in [".liveCelebration(", "LiveCelebrationRequest", "LiveCelebrationGate", "LiveCelebrationEnding"] {
                    XCTAssertFalse(text.contains(banned), "\(root)/\(file) uses \(banned)")
                }
            }
        }
        XCTAssertGreaterThan(scanned, 10)
    }
}
