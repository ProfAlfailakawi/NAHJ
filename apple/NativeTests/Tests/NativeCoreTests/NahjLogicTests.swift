import XCTest
@testable import NativeKit
@testable import NahjLogic

final class NahjLogicTests: XCTestCase {

    // MARK: Decoding what the server really sends (shapes captured from a local run of server.ts on its seed)

    func testTodayDecodesRealShapeAndKeepsUnmeasuredAsNil() throws {
        let json = """
        {"date":"الأحد","metrics":{"auditEventsToday":4,"auditEventsTodayBasis":"x","needsAttentionCount":5,"newLearnedItemsCount":4,
          "conflictsDetected":1,"skillsReadyToGraduate":0,"hoursSavedThisMonth":114.2,"driftCount":1},
         "needsAttention":[{"type":"approval","id":"appr_01"}],
         "institutionalMemoryCoverage":{"documentedSkills":3,"activeSkills":2,"singlePersonDependencies":1,
          "candidatesForAutomation":0,"undocumentedProcesses":null,"undocumentedBasis":"غير مقيس"},"activeWorkItems":[]}
        """
        let t = try KitAPI.decode(NToday.self, from: Data(json.utf8))
        XCTAssertEqual(t.metrics?.auditEventsToday, 4)
        XCTAssertEqual(t.metrics?.hoursSavedThisMonth ?? 0, 114.2, accuracy: 0.001)
        XCTAssertEqual(t.institutionalMemoryCoverage?.documentedSkills, 3)
        // «unmeasurable» stays nil: the screen prints «—», never a made-up zero.
        XCTAssertNil(t.institutionalMemoryCoverage?.undocumentedProcesses)
    }

    func testWorkItemDecodesTimelineAndIgnoresDetails() throws {
        let json = """
        {"workItems":[{"id":"wi_1023","code":"ADM-1023","title":"طلب قبول جديد","skillId":"sk","skillName":"تسجيل وقبول طالب جديد (KG)",
          "contactName":"أحمد فهد (ولي الأمر)","contactPhone":"+965","state":"waiting_approval","riskLevel":"high","assignedMode":"ai",
          "createdAt":"اليوم، 10:15 ص","updatedAt":"x","progressPercent":85,"currentStepTitle":"في انتظار اعتماد",
          "details":{"civilIdVerified":true,"missingDocs":["a"]},
          "timeline":[{"time":"10:15 ص","actor":"ai","title":"استلام رسالة","details":"تحديد النية","badge":"Intent Identified"},
                      {"time":"10:16 ص","actor":"human","title":"x"}]}]}
        """
        let list = try KitAPI.decode(NWorkList.self, from: Data(json.utf8))
        let w = list.workItems[0]
        XCTAssertEqual(w.code, "ADM-1023")
        XCTAssertEqual(w.progressPercent, 85)
        XCTAssertTrue(w.isAI)
        XCTAssertEqual(w.timeline.count, 2)
        XCTAssertEqual(w.timeline[0].badge, "Intent Identified")
        XCTAssertNil(w.timeline[1].badge)
        XCTAssertEqual(w.displayName, "أحمد فهد (ولي الأمر)")
    }

    func testWorkItemTolerantOfMissingFields() throws {
        let w = try KitAPI.decode(NWorkItem.self, from: Data(#"{"id":"w9"}"#.utf8))
        XCTAssertEqual(w.id, "w9")
        XCTAssertEqual(w.state, "queued")
        XCTAssertEqual(w.timeline.count, 0)
        XCTAssertEqual(w.displayName, "")
        XCTAssertThrowsError(try KitAPI.decode(NWorkItem.self, from: Data("{}".utf8)))
    }

    func testApprovalDecodesAndRiskRule() throws {
        let json = """
        {"approvalRequests":[{"id":"appr_01","workItemId":"wi_1023","workTitle":"طلب","actionName":"a & b","payload":{"x":1},
         "reasonCode":"POL-FIN-02_HIGH_VALUE_APPLICATION","reasonDescription":"يتطلب","riskLevel":"high","requiredRole":"manager",
         "requestedAt":"اليوم، 10:28 ص","status":"pending"},
         {"id":"appr_02","workItemId":"wi_2","workTitle":"y","reasonCode":"x","reasonDescription":"","riskLevel":"low","requiredRole":"manager","requestedAt":"","status":"approved"}]}
        """
        let list = try KitAPI.decode(NApprovalList.self, from: Data(json.utf8))
        XCTAssertEqual(NApprovals.pending(list.approvalRequests).map(\.id), ["appr_01"])
        XCTAssertEqual(NApprovals.byWork(list.approvalRequests), ["wi_1023": "appr_01"])
        XCTAssertTrue(list.approvalRequests[0].reasonRequiredByRisk)
        XCTAssertFalse(list.approvalRequests[1].reasonRequiredByRisk)
    }

    func testDecisionRecordDecodesEveryPart() throws {
        let json = """
        {"record":{"skill":{"id":"s","name":"تسجيل","version":3,"autonomyLevel":4,"changeSummary":"تحسين"},
          "policy":{"code":"POL-FIN-02_HIGH_VALUE_THRESHOLD","description":"d","riskLevel":"high","requiredRole":"manager","provenance":"Policy Engine Interception"},
          "evidence":[{"label":"السن","value":"5"}],"preview":[{"field":"amountKwd","before":"—","after":"1500"}],
          "compliance":{"preset":"retail","redactedFields":["patient"]},"reasonRequired":true}}
        """
        let r = try KitAPI.decode(NRecordAnswer.self, from: Data(json.utf8)).record
        XCTAssertEqual(r?.skill?.version, 3)
        XCTAssertEqual(r?.policy?.code, "POL-FIN-02_HIGH_VALUE_THRESHOLD")
        XCTAssertEqual(r?.evidence.first?.value, "5")
        XCTAssertEqual(r?.preview.first?.field, "amountKwd")
        XCTAssertEqual(r?.compliance?.redactedFields, ["patient"])
        XCTAssertEqual(r?.reasonRequired, true)
        // A record with nothing in it still decodes (the page treats the record as an addition).
        let empty = try KitAPI.decode(NRecordAnswer.self, from: Data(#"{"record":{}}"#.utf8)).record
        XCTAssertEqual(empty?.evidence.count, 0)
        XCTAssertNil(empty?.skill)
    }

    func testProposalDecodesNestedEvidenceAndSurvivesTheCache() throws {
        let json = """
        {"proposals":[{"id":"prop_c","type":"conflict","title":"تضارب (Waiting List)","titleEn":"Conflict","detectedAt":"x","observedCasesCount":38,
          "confidence":88,"summary":"s","status":"pending",
          "evidence":{"methodA":{"name":"أ","percentage":78,"durationMin":4.2,"errorRate":1.2},"methodB":{"name":"ب","percentage":22.5,"durationMin":8.5,"errorRate":0},"details":"تفصيل"},
          "clarifications":[{"id":"clr_1","question":"ما هي؟","options":["أ","ب"]}]}]}
        """
        let list = try KitAPI.decode(NLearnList.self, from: Data(json.utf8))
        let p = list.proposals[0]
        XCTAssertEqual(p.methodA?.percentage, 78)
        XCTAssertEqual(p.methodB?.percentage ?? 0, 22.5, accuracy: 0.001)
        XCTAssertEqual(p.details, "تفصيل")
        XCTAssertEqual(p.clarifications[0].options, ["أ", "ب"])
        // The offline cache keeps the same shape: a cached reading decodes exactly like a fresh one.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nahj-tests-" + UUID().uuidString)
        let store = KitStore(namespace: "t", directory: dir)
        store.identity = "acc_1"
        store.save(list, key: "learn")
        XCTAssertEqual(store.load(NLearnList.self, key: "learn")?.value, list)
        store.identity = "acc_2"
        XCTAssertNil(store.load(NLearnList.self, key: "learn"), "another account never reads this one's cache")
        try? FileManager.default.removeItem(at: dir)
    }

    func testTodayBundleSurvivesTheCacheAndDerivesLikeThePage() throws {
        let b = bundle()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nahj-tests-" + UUID().uuidString)
        let store = KitStore(namespace: "t", directory: dir)
        store.identity = "acc_1"
        store.save(b, key: "today")
        XCTAssertEqual(store.load(NTodayBundle.self, key: "today")?.value, b)
        try? FileManager.default.removeItem(at: dir)
        // needsYou = pending approvals + open conflicts/drifts (a resolved conflict and an improvement do not count).
        XCTAssertEqual(b.needsYou, 1 + 2)
        XCTAssertEqual(b.pendingApprovals.count, 1)
        XCTAssertEqual(b.activeWork.map(\.id), ["w1", "w2", "w3"])
        XCTAssertFalse(b.isFresh)
    }

    func testPageDataDecoding() {
        let d = NPageData.decode(["v": 1, "account": "acc_1", "authenticated": true, "role": "admin", "locale": "en", "approval": "appr_01", "demo": false])
        XCTAssertEqual(d, NPageData(account: "acc_1", authenticated: true, role: "admin", arabic: false, approval: "appr_01", demo: false))
        // A visitor: no account, no approval, Arabic by default.
        let v = NPageData.decode(["v": 1, "account": NSNull(), "authenticated": false, "role": NSNull(), "locale": "ar", "approval": NSNull(), "demo": false])
        XCTAssertNil(v?.account); XCTAssertNil(v?.approval); XCTAssertTrue(v?.arabic ?? false)
        XCTAssertNil(NPageData.decode(["account": "x"]), "an unknown snapshot version is ignored")
        XCTAssertNil(NPageData.decode(nil))
        XCTAssertNil(NPageData.decode(["v": 1, "account": "", "authenticated": false])?.account)
    }

    // MARK: Work

    private func w(_ id: String, _ state: String, mode: String = "ai") -> NWorkItem {
        try! KitAPI.decode(NWorkItem.self, from: Data(#"{"id":"\#(id)","state":"\#(state)","assignedMode":"\#(mode)"}"#.utf8))
    }

    func testWorkFiltersMatchThePage() {
        let items = [w("1", "queued"), w("2", "waiting_approval"), w("3", "escalated"), w("4", "completed"), w("5", "executing")]
        XCTAssertEqual(NWork.filter(items, .all).count, 5)
        XCTAssertEqual(NWork.filter(items, .live).map(\.id), ["1", "5"])
        XCTAssertEqual(NWork.filter(items, .approval).map(\.id), ["2", "3"])
        XCTAssertEqual(NWork.filter(items, .done).map(\.id), ["4"])
        XCTAssertEqual(NWork.counts(items)[.approval], 2)
        XCTAssertEqual(NWork.notCompleted(items), 4)
    }

    func testWorkStepsFollowTheStateAlone() {
        func states(_ s: String) -> [NStep.State] { NWork.steps(s, arabic: true).map(\.state) }
        XCTAssertEqual(states("queued"), [.current, .pending, .pending, .pending, .pending, .pending])
        XCTAssertEqual(states("executing"), [.done, .done, .done, .done, .current, .pending])
        XCTAssertEqual(states("completed"), [.done, .done, .done, .done, .done, .done])
        // The approval gate is drawn stopped at the gate; nothing is invented after it.
        XCTAssertEqual(states("needs_human_decision"), [.done, .done, .done, .blocked, .pending, .pending])
        XCTAssertEqual(states("escalated"), [.done, .returned, .pending])
        XCTAssertEqual(states("human_takeover"), [.blocked])
        XCTAssertEqual(states("in_progress"), [.current])
        XCTAssertEqual(NWork.steps("something_new", arabic: false).first?.label, "something_new", "an unknown state shows as it came")
        XCTAssertEqual(NWork.steps("waiting_approval", arabic: false)[3].label, "Waiting for your approval")
    }

    func testFunnelShowsEscalatedOnlyWhenACaseIsThere() {
        XCTAssertEqual(NWork.funnel([w("1", "queued")]).count, 6)
        let f = NWork.funnel([w("1", "queued"), w("2", "escalated")])
        XCTAssertEqual(f.count, 7)
        XCTAssertEqual(f.last?.state, "escalated")
        XCTAssertEqual(f.last?.count, 1)
    }

    // MARK: Learn

    func testLearnStatsAreDerivedFromTheSignals() {
        let s = NLearn.stats(bundle().proposals)
        XCTAssertEqual(s.open, 3)
        XCTAssertEqual(s.observedCases, 38 + 10 + 5 + 7)
        XCTAssertEqual(s.conflicts, 3)       // conflict + process_drift, resolved or not, as the page counts them
        XCTAssertEqual(s.improvements, 1)
        XCTAssertEqual(s.resolvedShare, 25)  // 1 of 4
        XCTAssertEqual(NLearn.stats([]).resolvedShare, 0)
    }

    func testLearnQuestionIsTheFirstUnansweredElseTheFirst() throws {
        let p = try KitAPI.decode(NProposal.self, from: Data("""
        {"id":"p","clarifications":[{"id":"a","question":"1","options":["x"],"selectedAnswer":"x"},{"id":"b","question":"2","options":["y"]}]}
        """.utf8))
        XCTAssertEqual(NLearn.question(of: p)?.id, "b")
        var answered = p
        answered.clarifications[1].selectedAnswer = "y"
        XCTAssertEqual(NLearn.question(of: answered)?.id, "a")
        XCTAssertNil(NLearn.question(of: try KitAPI.decode(NProposal.self, from: Data(#"{"id":"q"}"#.utf8))))
    }

    func testClarifyBodyIsWhatTheServerReads() {
        let b = NLearn.answerBody(proposalId: "p", clarificationId: "c", answer: "خيار")
        XCTAssertEqual(b["proposalId"] as? String, "p")
        XCTAssertEqual(b["clarificationId"] as? String, "c")
        XCTAssertEqual(b["selectedAnswer"] as? String, "خيار")
        XCTAssertEqual(b.count, 3)
        XCTAssertEqual(NLearn.kindLabel("conflict", arabic: true), "تعارض")
        XCTAssertEqual(NLearn.kindLabel("outdated_source", arabic: false), "STALE")
    }

    // MARK: Approvals: the reason rule and the request body

    func testReasonIsMandatoryByRecordElseByRisk() throws {
        let high = try KitAPI.decode(NApproval.self, from: Data(#"{"id":"a","riskLevel":"high"}"#.utf8))
        let low = try KitAPI.decode(NApproval.self, from: Data(#"{"id":"b","riskLevel":"low"}"#.utf8))
        XCTAssertTrue(NApprovals.reasonRequired(approval: high, record: nil))
        XCTAssertFalse(NApprovals.reasonRequired(approval: low, record: nil))
        let record = try KitAPI.decode(NDecisionRecord.self, from: Data(#"{"reasonRequired":false}"#.utf8))
        XCTAssertFalse(NApprovals.reasonRequired(approval: high, record: record), "the record wins when it arrived")
        XCTAssertTrue(NApprovals.reasonMissing(required: true, reason: "ab"))
        XCTAssertTrue(NApprovals.reasonMissing(required: true, reason: "  a  "))
        XCTAssertFalse(NApprovals.reasonMissing(required: true, reason: "راجعت"))
        XCTAssertFalse(NApprovals.reasonMissing(required: false, reason: ""))
    }

    func testDecisionBodyTrimsAndCapsTheReason() {
        let a = NApprovals.decisionBody(approved: true, reason: "  راجعتُ المستندات  ")
        XCTAssertEqual(a["decision"] as? String, "approved")
        XCTAssertEqual(a["comments"] as? String, "راجعتُ المستندات")
        let r = NApprovals.decisionBody(approved: false, reason: String(repeating: "س", count: 1500))
        XCTAssertEqual(r["decision"] as? String, "rejected")
        XCTAssertEqual((r["comments"] as? String)?.count, 1000)
    }

    // MARK: Requests: CSRF and language come from the page, the body is the server's own shape

    @MainActor func testRequestsDoNotCarryACSRFTokenOfTheirOwn() throws {
        // The token is the page's double-submit cookie: native requests never read it (the page adds it inside the web view).
        let session = KitSession(config: KitConfig(appName: "T", baseURL: URL(string: "https://nahj.example.test")!, accentLight: "#000000", accentDark: "#ffffff",
                                                   backgroundLight: "#ffffff", backgroundDark: "#000000", cacheNamespace: "nahj-t"))
        let req = try session.api.request("POST", "/api/approvals/appr_01/decide", body: Data("{}".utf8))
        XCTAssertNil(req.value(forHTTPHeaderField: "X-CSRF-Token"))
        XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(req.url?.path, "/api/approvals/appr_01/decide")
    }

    func testPathSegmentCannotBreakOutOfItsPlace() {
        XCTAssertEqual(NahjPath.segment("appr_01"), "appr_01")
        XCTAssertEqual(NahjPath.segment("wi-1023"), "wi-1023")
        XCTAssertEqual(NahjPath.segment("../../auth/accounts"), "authaccounts")
        XCTAssertEqual(NahjPath.segment(".."), "")
        XCTAssertEqual(NahjPath.segment("a/b?c#d"), "abcd")
    }

    func testServerErrorMessagesReachThePerson() {
        // The server answers errors as {"success":false,"message":"…"}.
        let e = KitAPI.classify(status: 409, body: Data(#"{"success":false,"message":"حُسم هذا الطلب من قبل."}"#.utf8), session: nil)
        XCTAssertEqual(e.message, "حُسم هذا الطلب من قبل.")
        let f = KitAPI.classify(status: 403, body: Data(#"{"success":false,"code":"APPROVER_ROLE","message":"تشترط سياسته اعتماد مشرف"}"#.utf8), session: nil)
        XCTAssertEqual(f.message, "تشترط سياسته اعتماد مشرف")
    }

    func testPaymentRequiredNeverNamesAPlanOrAPrice() {
        // App Store 3.1.1: on iOS nothing native shows plans or prices; 402 says only that the subscription is not active.
        for text in [NErrors.paymentRequiredAR, NErrors.paymentRequiredEN] {
            XCTAssertNil(text.range(of: "[0-9٠-٩]", options: .regularExpression))
            XCTAssertNil(text.range(of: "KWD|USD|د\\.ك|\\$", options: .regularExpression))
        }
    }

    // MARK: Words for the server's codes (same wording as the page's lib/labels.ts)

    func testReasonLabelsByPrefix() {
        XCTAssertEqual(NLabels.reason("POL-FIN-02_HIGH_VALUE_THRESHOLD", arabic: true), "مبلغ يتجاوز حدّ الصلاحية المالية")
        XCTAssertEqual(NLabels.reason("POL-FIN-02_REFUND", arabic: false), "Refund needs approval")
        XCTAssertEqual(NLabels.reason("CMP-LAW-CONFLICT-UNCHECKED-1", arabic: true), "تعارض مصالح لم يُفحص")
        XCTAssertEqual(NLabels.reason("CMP-LAW-CONFLICT-1", arabic: true), "تعارض مصالح")
        XCTAssertEqual(NLabels.reason("POL-XYZ-9", arabic: false), "Policy rule")
        XCTAssertEqual(NLabels.reason("anything", arabic: true), "قاعدة اعتماد")
    }

    func testRiskRoleAndStateLabels() {
        XCTAssertEqual(NLabels.risk("critical", arabic: true), "خطورة حرجة")
        XCTAssertEqual(NLabels.risk("low", arabic: false), "Low risk")
        XCTAssertEqual(NLabels.risk("weird", arabic: true), "weird")
        XCTAssertEqual(NLabels.role("manager", arabic: true), "المدير")
        XCTAssertEqual(NLabels.role("manager", arabic: false), "manager")
        XCTAssertEqual(NLabels.workState("waiting_approval", arabic: true), "بانتظار اعتمادك")
        XCTAssertEqual(NLabels.workState("human_takeover", arabic: false), "Taken over by staff")
        XCTAssertEqual(NLabels.badge("Human Takeover", arabic: true), "استلام بشري")
        XCTAssertEqual(NLabels.badge("Human Takeover", arabic: false), "Human Takeover")
        XCTAssertEqual(NLabels.field("amountKwd", arabic: true), "المبلغ (د.ك)")
        XCTAssertEqual(NLabels.field("unknownField", arabic: true), "unknownField")
    }

    func testProvenanceLabels() {
        XCTAssertEqual(NLabels.provenance("Policy Engine Interception", arabic: true), "إيقاف من محرّك السياسات")
        XCTAssertEqual(NLabels.provenance("حزمة القطاع: clinic", arabic: true), "حزمة القطاع: عيادة ومركز طبي")
        XCTAssertEqual(NLabels.provenance("حزمة القطاع: clinic", arabic: false), "Sector pack: clinic")
        XCTAssertEqual(NLabels.provenance("نسخة احتياطية", arabic: false), "Backup")
        XCTAssertEqual(NLabels.provenance("حزمة القطاع: x y", arabic: true), "حزمة القطاع: x y")
    }

    func testDataTextDropsDuplicatedEnglishGlossesInArabicOnly() {
        XCTAssertEqual(NLabels.dataText("تضارب رُصد في معالجة قائمة انتظار KG2 (Waiting List)", arabic: true), "تضارب رُصد في معالجة قائمة انتظار الروضة الثانية")
        XCTAssertEqual(NLabels.dataText("طلب قبول جديد: يوسف أحمد (مرحلة الروضة KG2)", arabic: true), "طلب قبول جديد: يوسف أحمد (مرحلة الروضة)".replacingOccurrences(of: "(مرحلة الروضة)", with: "(مرحلة الروضة الثانية)"))
        XCTAssertEqual(NLabels.dataText("تسجيل وقبول طالب جديد (KG)", arabic: true), "تسجيل وقبول طالب جديد (الروضة)")
        XCTAssertEqual(NLabels.dataText("تحديد الصف والاستعلام من SIS", arabic: true), "تحديد الصف والاستعلام من نظام السجلات")
        XCTAssertEqual(NLabels.dataText("مزامنة Future SIS Core", arabic: true), "مزامنة Future SIS Core", "product names stay as they are")
        // English view: as received. Text with no Arabic: as received.
        XCTAssertEqual(NLabels.dataText("Conflict KG2 (Waiting List)", arabic: false), "Conflict KG2 (Waiting List)")
        XCTAssertEqual(NLabels.dataText("Plain English", arabic: true), "Plain English")
        XCTAssertEqual(NLabels.dataText(nil, arabic: true), "")
    }

    func testNumbersPrintLikeThePage() {
        XCTAssertEqual(NNumbers.plain(114.2), "114.2")
        XCTAssertEqual(NNumbers.plain(114), "114")
        XCTAssertEqual(NNumbers.plain(0), "0")
        XCTAssertEqual(NNumbers.hours(5, arabic: true), "5 ساعة")
        XCTAssertEqual(NNumbers.hours(5.5, arabic: false), "5.5h")
    }

    // MARK: Fixtures

    private func bundle() -> NTodayBundle {
        let work = (1...4).map { w("w\($0)", $0 == 4 ? "completed" : "executing") }
        let approvals = try! KitAPI.decode(NApprovalList.self, from: Data("""
        {"approvalRequests":[{"id":"a1","workItemId":"w1","status":"pending","riskLevel":"high"},{"id":"a2","workItemId":"w2","status":"rejected"}]}
        """.utf8)).approvalRequests
        let proposals = try! KitAPI.decode(NLearnList.self, from: Data("""
        {"proposals":[{"id":"p1","type":"conflict","observedCasesCount":38,"status":"pending"},
                      {"id":"p2","type":"process_drift","observedCasesCount":10,"status":"pending"},
                      {"id":"p3","type":"improvement","observedCasesCount":5,"status":"pending"},
                      {"id":"p4","type":"conflict","observedCasesCount":7,"status":"resolved"}]}
        """.utf8)).proposals
        let today = try! KitAPI.decode(NToday.self, from: Data(#"{"metrics":{"auditEventsToday":2,"hoursSavedThisMonth":3},"institutionalMemoryCoverage":{"documentedSkills":1}}"#.utf8))
        return NTodayBundle(today: today, approvals: approvals, proposals: proposals, work: work)
    }
}
