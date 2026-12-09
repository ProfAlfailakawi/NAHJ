import XCTest
@testable import NahjLogic

/// The native sections must say what the page says: same words for engine codes, same arithmetic, same honesty rules.
final class NahjParityTests: XCTestCase {
    private func json(_ raw: String) throws -> NJSON { try JSONDecoder().decode(NJSON.self, from: Data(raw.utf8)) }

    func testActionCodesNeverShowRaw() {
        XCTAssertEqual(NWords.action("APPROVE_ACTION_EXECUTION", arabic: true), "اعتماد وتنفيذ")
        XCTAssertEqual(NWords.action("POL_MED_02", arabic: true), "قاعدة POL-MED-02")
        XCTAssertEqual(NWords.action("RUN_SHADOW_COMPARISON", arabic: false), "Run shadow comparison")
        XCTAssertEqual(NWords.action("bookCampusTour", arabic: false), "bookCampusTour")
        XCTAssertEqual(NWords.action("UNKNOWN thing", arabic: true), "UNKNOWN thing")
        XCTAssertEqual(NWords.actor("Skill Executor", arabic: true), "منفّذ المهارات")
        XCTAssertEqual(NWords.actor("النظام", arabic: false), "System")
    }

    func testSectorDescriptionIsEnglishInEnglish() {
        XCTAssertEqual(NWords.sectorDescription(code: "law", arabicText: "قضايا", arabic: false), "Cases, procedural deadlines, conflict checks and engagement fees.")
        XCTAssertEqual(NWords.sectorDescription(code: "law", arabicText: "قضايا", arabic: true), "قضايا")
        XCTAssertEqual(NWords.sectorDescription(code: "new", arabicText: "جديد", arabic: false), "جديد")
    }

    func testWordsForMeasuresAndStamps() {
        XCTAssertEqual(NWords.measureBasis("مهارات موقوفة بمفتاح إيقاف.", arabic: false), "Skills stopped by a kill switch.")
        XCTAssertEqual(NWords.stamp("أمس، 09:55 ص", arabic: false), "Yesterday, 09:55 AM")
        XCTAssertEqual(NWords.stamp("اليوم، 21:13 م", arabic: true), "اليوم، 21:13 م")
        XCTAssertEqual(NWords.latency(35, arabic: true), "35 مللي ثانية")
        XCTAssertEqual(NWords.latency(nil, arabic: false), "—")
        XCTAssertEqual(NWords.decision("ISSUE_REFUND", arabic: false), "Issue the refund")
        XCTAssertEqual(NWords.weekday(day: "2026-12-09", fallback: "الأربعاء", arabic: false), "Wednesday")
        XCTAssertEqual(NWords.weekday(day: "2026-12-09", fallback: "الأربعاء", arabic: true), "الأربعاء")
        XCTAssertTrue(NWords.trendReason("كل النشاط في يوم واحد (2026-12-01)", arabic: false).contains("(2026-12-01)"))
        XCTAssertEqual(NWords.ladder(6, arabic: true), "تنفيذ آلي")
    }

    func testBypassHasThreeStates() throws {
        XCTAssertEqual(NBypass.read(try json(#"{"value":null,"basis":"b","sampleSize":0}"#)), .unmeasured)
        XCTAssertEqual(NBypass.read(.null), .unmeasured)
        XCTAssertEqual(NBypass.read(try json(#"{"value":0,"basis":"b","sampleSize":4}"#)), .none)
        XCTAssertEqual(NBypass.read(try json(#"{"value":2,"basis":"b","sampleSize":4}"#)), .found(2))
        let m = NMeasure(try json(#"{"value":null,"basis":"x","sampleSize":3}"#))
        XCTAssertEqual(m.text(suffix: "%"), "—")
        XCTAssertEqual(m.sampleSize, 3)
    }

    func testGovernanceShares() throws {
        let d = try json(#"{"L0":1,"L1":1,"L2":0,"L5":2}"#)
        XCTAssertEqual(NGovernance.ladder(d), [1, 1, 0, 0, 0, 2, 0])
        XCTAssertEqual(NGovernance.observedShare(d), 50)
        XCTAssertEqual(NGovernance.highRiskShare(try json(#"{"high":1,"critical":1,"total":8}"#)), 25)
        XCTAssertEqual(NGovernance.observedShare(.null), 0)
    }

    func testUnevaluatedShadowIsNeitherMatchNorDrift() throws {
        let cases = try json(#"[{"resultStatus":"pass"},{"resultStatus":"fail"},{"resultStatus":"pass"},{}]"#).array
        let shadow = try json(#"""
        [{"evaluated":true,"matched":true,"aiAction":"A"},
         {"evaluated":true,"matched":false,"aiAction":"B"},
         {"evaluated":false,"matched":false},
         {"matched":false}]
        """#).array
        let p = NPractice(cases: cases, shadow: shadow)
        XCTAssertEqual(p.passed, 2)
        XCTAssertEqual(p.passRate, 67)                       // over the three that ran
        XCTAssertEqual(p.compared, 3)                        // the explicitly unevaluated one is out
        XCTAssertEqual(p.skipped, 1)
        XCTAssertEqual(p.matched, 1)
        XCTAssertEqual(p.agreement, 50)                      // over the two really measured
        XCTAssertFalse(p.practiceDone)
        XCTAssertEqual(p.steps(arabic: false).map(\.state), [.current, .pending, .pending])
        XCTAssertEqual(shadow.map(NPractice.shadowState), [.match, .drift, .unmeasured, .pending])
    }

    func testGraduationStepsFollowTheGate() throws {
        let cases = try json(#"[{"resultStatus":"pass"},{"resultStatus":"pass"}]"#).array
        let shadow = try json(#"[{"evaluated":true,"matched":true,"aiAction":"A"}]"#).array
        let p = NPractice(cases: cases, shadow: shadow)
        XCTAssertTrue(p.practiceDone && p.shadowDone)
        XCTAssertEqual(p.steps(arabic: true).map(\.state), [.done, .done, .current])
        XCTAssertNil(NPractice(cases: [], shadow: []).passRate)
    }

    func testAuditFiltersSearchAndDays() throws {
        let events = try json(#"""
        [{"id":"1","action":"APPROVE_ACTION_EXECUTION","actorType":"human","actorName":"سارة","risk":"high","timestamp":"اليوم، 21:13 م","at":"2026-12-09T18:13:00Z"},
         {"id":"2","action":"AUTO","actorType":"ai","actorName":"نهج","risk":"low","timestamp":"اليوم، 20:00 م","at":"2026-12-09T17:00:00Z"},
         {"id":"3","action":"PING","actorType":"system","actorName":"Connector Health Monitor","risk":"low","timestamp":"أمس، 09:55 ص","at":"2026-12-08T06:55:00Z"},
         {"id":"4","action":"X","actorType":"system","risk":"critical","timestamp":"2026-11-01"}]
        """#).array
        let c = NAudit.counts(events)
        XCTAssertEqual(c[.all], 4); XCTAssertEqual(c[.ai], 1); XCTAssertEqual(c[.human], 1); XCTAssertEqual(c[.system], 2); XCTAssertEqual(c[.risk], 2)
        XCTAssertEqual(NAudit.filter(events, kind: .all, query: "اعتماد").map { $0["id"].string }, ["1"])   // by the Arabic label
        XCTAssertEqual(NAudit.filter(events, kind: .system, query: "").count, 2)
        let runs = NAudit.dayRuns(events, arabic: true)
        XCTAssertEqual(runs[0], NAuditDay(day: "اليوم", risks: ["high", "low"]))
        XCTAssertEqual(runs[2]?.day, "أمس")
        XCTAssertNil(runs[3])                                  // no day in its stamp: no header
        XCTAssertEqual(NAudit.dayRuns(events, arabic: false)[0]?.day, "Today")
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let heat = NAudit.heat(events, arabic: false, calendar: utc)
        XCTAssertEqual(heat.map(\.all), [1, 2])                // oldest first; the event without `at` stays out
        XCTAssertEqual(heat.map(\.risky), [0, 1])
    }

    func testPeopleGridAndAbsence() throws {
        let cov = try json(#"""
        {"people":[
          {"name":"علي","skills":[{"id":"s1","name":"قبول","covered":false,"backups":[]},{"id":"s2","name":"رسوم","covered":true,"backups":["منى"]}]},
          {"name":"هند","skills":[{"id":"s3","name":"نقل","covered":true,"backups":[]}]}
        ]}
        """#)
        let g = NPeopleGrid(coverage: cov)
        XCTAssertEqual(g.skills.map(\.id), ["s1", "s2", "s3"])
        XCTAssertEqual(g.names, ["علي", "هند", "منى"])
        XCTAssertEqual(g.cell(person: "علي", skill: "s1"), .sole)
        XCTAssertEqual(g.cell(person: "علي", skill: "s2"), .covered)
        XCTAssertEqual(g.cell(person: "منى", skill: "s2"), .backup)
        XCTAssertEqual(g.cell(person: "هند", skill: "s1"), .none)
        let work = try json(#"[{"skillId":"s1","state":"executing"},{"skillId":"s1","state":"completed"},{"skillId":"s2","state":"queued"}]"#).array
        let a = g.absence(of: "علي", work: work)
        XCTAssertEqual(a.stalled.map(\.id), ["s1"])
        XCTAssertEqual(a.carried.map(\.id), ["s2"])
        XCTAssertEqual(a.stoppedCases, 1)
        XCTAssertTrue(g.absence(of: "هند", work: work).stalled.isEmpty)   // declared covered: not stalled
        XCTAssertNil(NPeopleGrid.backupBody(name: "   "))
        XCTAssertEqual(NPeopleGrid.backupBody(name: " منى ")?["name"] as? String, "منى")
        XCTAssertEqual((NPeopleGrid.backupBody(name: String(repeating: "x", count: 100))?["name"] as? String)?.count, 80)
    }

    func testReadsMatchThePage() {
        XCTAssertEqual(NMoreRead.connections.optional.map(\.path), ["/api/firebase/status"])
        XCTAssertEqual(NMoreRead.people.optional.map(\.path), ["/api/work"])
        XCTAssertTrue(NMoreRead.audit.optional.isEmpty)
    }
}
