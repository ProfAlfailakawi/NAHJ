import Foundation

// MARK: - The sections that read lists only (skills, practice, control, audit, impact, connections, people, sector)
//
// These native screens show what the server already answers and write nothing, except the emergency pause on the
// control screen. The shapes are large and the screens read few fields, so the answer is kept as loosely typed
// JSON (`NJSON`): a field the server adds or drops never breaks an older app, and a missing one reads as empty.
// Pure Foundation: the unit tests (apple/NativeTests) run this very file.

indirect enum NJSON: Codable, Equatable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([NJSON])
    case object([String: NJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([NJSON].self) { self = .array(a) }
        else if let o = try? c.decode([String: NJSON].self) { self = .object(o) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    subscript(key: String) -> NJSON {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }
    var array: [NJSON] { if case .array(let a) = self { return a }; return [] }
    var string: String? {
        switch self {
        case .string(let s): return s.isEmpty ? nil : s
        case .number(let d): return NNumbers.plain(d)
        default: return nil
        }
    }
    var double: Double? {
        switch self {
        case .number(let d): return d
        case .string(let s): return Double(s)
        case .object(let o): return o["value"]?.double      // a measure: { value, basis, n }
        default: return nil
        }
    }
    var int: Int? { double.flatMap { $0.isFinite ? Int($0.rounded()) : nil } }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }
    /// The sentence a person reads: the Arabic or the English field, whichever the page's language asks for.
    func text(_ key: String, _ enKey: String? = nil, arabic: Bool) -> String {
        if !arabic, let enKey, let e = self[enKey].string { return e }
        return self[key].string ?? self[enKey ?? ""].string ?? ""
    }
}

/// What a read screen asks for: one or more GETs, merged under their names.
struct NMoreRead: Equatable {
    let key: String
    let parts: [(name: String, path: String)]
    /// Read alongside, but a failure there (a role that may not read it, an older server) leaves it empty instead of
    /// failing the screen: the page treats these the same way (`apiOrNull`).
    var optional: [(name: String, path: String)] = []
    static func == (a: NMoreRead, b: NMoreRead) -> Bool { a.key == b.key }

    static let practice = NMoreRead(key: "practice", parts: [("practice", "/api/practice")])
    static let control = NMoreRead(key: "control", parts: [("governance", "/api/governance"), ("autopilot", "/api/autopilot/status")])
    static let audit = NMoreRead(key: "audit", parts: [("audit", "/api/audit")])
    static let analytics = NMoreRead(key: "analytics", parts: [("analytics", "/api/analytics")])
    static let connections = NMoreRead(key: "connections", parts: [("connections", "/api/connections")],
                                       optional: [("firebase", "/api/firebase/status")])
    /// The work list lets the absence simulation say how many live cases would stop (the page passes it the same way).
    static let people = NMoreRead(key: "people", parts: [("people", "/api/people/coverage")], optional: [("work", "/api/work")])
    static let sectors = NMoreRead(key: "sectors", parts: [("sectors", "/api/sectors")])
}

/// Words and numbers for these screens (pure, so they are tested).
enum NMore {
    static func percent(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "—" }
        return NNumbers.plain((v * 10).rounded() / 10) + "%"
    }
    /// The skill's autonomy as the page names it: L0…L6.
    static func level(_ n: Int?) -> String { "L\(max(0, min(6, n ?? 0)))" }

    static func skillStatus(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "draft": return arabic ? "مسوّدة" : "Draft"
        case "proposed": return arabic ? "مقترحة" : "Proposed"
        case "approved": return arabic ? "معتمدة" : "Approved"
        case "practicing": return arabic ? "تتدرّب" : "Practising"
        case "shadow": return arabic ? "في الظل" : "Shadow"
        case "active": return arabic ? "فعّالة" : "Active"
        case "paused": return arabic ? "موقوفة" : "Paused"
        default: return s ?? ""
        }
    }
    static func risk(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "low": return arabic ? "منخفضة" : "Low"
        case "medium": return arabic ? "متوسطة" : "Medium"
        case "high": return arabic ? "عالية" : "High"
        case "critical": return arabic ? "حرجة" : "Critical"
        default: return s ?? ""
        }
    }
    static func connectorStatus(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "healthy": return arabic ? "سليمة" : "Healthy"
        case "degraded": return arabic ? "متدهورة" : "Degraded"
        case "disconnected": return arabic ? "غير متصلة" : "Disconnected"
        default: return s ?? ""
        }
    }
    static func audit(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "success": return arabic ? "نجح" : "Success"
        case "warning": return arabic ? "تنبيه" : "Warning"
        case "intercepted": return arabic ? "اعتُرض" : "Intercepted"
        default: return s ?? ""
        }
    }

    /// The emergency pause needs a reason of 3 characters or more (the server's own rule).
    static func validReason(_ raw: String) -> Bool { raw.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 }
    static func pauseBody(reason: String) -> [String: Any] { ["reason": reason.trimmingCharacters(in: .whitespacesAndNewlines)] }
}

// MARK: - Words for engine codes (ported from src/lib/labels.ts, same tables, so the native screens read as the page does)

enum NWords {
    static let actionAR: [String: String] = [
        "APPROVE_ACTION_EXECUTION": "اعتماد وتنفيذ",
        "REJECT_ACTION_EXECUTION": "رفض طلب",
        "PROMOTE_SKILL_AUTONOMY": "تغيير مستوى الاستقلالية",
        "ROLLBACK_SKILL_VERSION": "استرجاع إصدار مهارة",
        "KILL_SWITCH_ENGAGED": "إيقاف مهارة",
        "KILL_SWITCH_DISENGAGED": "استئناف مهارة",
        "EMERGENCY_PAUSE_AUTOPILOT": "إيقاف طارئ للتنفيذ الآلي",
        "EMERGENCY_RESUME_AUTOPILOT": "استئناف بعد الإيقاف الطارئ",
        "HUMAN_TAKEOVER": "استلام بشري",
        "RESUME_AI_EXECUTION": "إعادة التنفيذ إلى نهج",
        "RUN_SHADOW_COMPARISON": "مقارنة قرار نهج بقرار الموظف",
        "ASSIGN_SKILL_BACKUP": "إسناد بديل لمهارة",
        "UPDATE_SKILL_TRANSLATION": "تحديث النص الإنجليزي",
        "ORGANIZATION_CONFIGURED": "إعداد المؤسسة",
        "APPLY_SECTOR_PACK": "تطبيق حزمة القطاع",
        "REQUEST_APPROVAL": "طلب اعتماد",
        "BOOK_CALENDAR_SLOT": "حجز موعد في التقويم",
        "VERIFY_DOCUMENT_QUALITY": "فحص جودة المستند",
        "QUERY_SIS_SEAT_CAPACITY": "استعلام المقاعد المتاحة",
        "POLICY_INTERCEPT": "إيقاف بقاعدة سياسة",
        "APPROVAL_REJECTED": "رُفض الاعتماد",
        "WORK_EVENT": "حدث في معاملة",
        "HUMAN": "تدخّل موظف",
        "APPROVAL": "طلب اعتماد",
        "BOOKED": "حجز",
        "TRIAGE_OK": "فرز سليم",
        "COVERAGE": "مطابقة التغطية",
        "CONFLICT": "تعارض مصالح",
        "DEADLINE": "مهلة إجرائية",
        "TRACKING": "تتبّع شحنة",
        "DELAY": "تأخّر شحنة",
        "CLOSED": "إغلاق طلب",
        "DISPATCH": "إرسال فنّي",
        "AUTO": "تنفيذ آلي",
        "EXPORT_FULL_STATE": "تصدير البيانات",
        "EXPORT_LEDGER": "تصدير السجل",
        "RUN_BACKUP": "نسخ احتياطي",
        "START_TEACH_AI_SESSION": "بدء جلسة تعليم",
        "SYNTHESIZE_TAUGHT_SKILL": "صياغة مهارة من الشرح",
        "APPROVE_AND_CODIFY_TAUGHT_SKILL": "اعتماد مهارة مُعلَّمة",
        "EXECUTE_PRACTICE_EVALS": "تشغيل التدرّب",
        "RESOLVE_CLARIFICATION_RULE": "حسم قاعدة توضيح",
        "REGISTER_MCP_SERVER": "تسجيل خادم أدوات ذكاء",
        "getOfficialFees": "جلب الرسوم المعتمدة",
        "checkSeatAvailability": "فحص المقاعد المتاحة",
        "verifyCivilIdQuality": "فحص صورة البطاقة المدنية",
        "sendPaymentLink": "إرسال رابط الدفع",
        "applyFeeDiscount": "تطبيق خصم على الرسوم",
        "answerOutsidePolicy": "ردّ خارج السياسة",
        "bookCampusTour": "حجز جولة تعريفية",
        "createApplicationRecord": "إنشاء ملف طلب",
        "escalateToHuman": "تحويل إلى موظف",
        "assignBusRoute": "تخصيص خط الحافلة",
        "issueTranscript": "إصدار كشف درجات",
        "notifyAbsence": "إشعار غياب",
        "reconcileInstallment": "مطابقة قسط",
        "rejectUnverifiedDoc": "رفض مستند غير متحقَّق",
        "verifyIdentity": "التحقق من الهوية",
        "verifyCoverage": "مطابقة التغطية",
        "notifyPatient": "إشعار المريض",
        "notifyPatientOfCopay": "إبلاغ المريض بمبلغ التحمّل",
        "createAppointment": "إنشاء موعد",
        "routeToReception": "تحويل إلى الاستقبال",
        "checkAvailability": "فحص المواعيد المتاحة",
        "submitClaim": "تقديم مطالبة",
        "computeFee": "احتساب الأتعاب",
        "computeDeadline": "احتساب المهلة",
        "classifyMatter": "تصنيف القضية",
        "classifyConflict": "تصنيف التعارض",
        "draftAppealSkeleton": "مسودة هيكل الاستئناف",
        "searchParties": "البحث عن الأطراف",
        "prepareMemo": "إعداد مذكرة",
        "scheduleReminder": "جدولة تذكير",
        "sendFeeQuote": "إرسال عرض الأتعاب",
        "validateClaim": "التحقق من المطالبة",
        "readInvoice": "قراءة الفاتورة",
        "computeEta": "احتساب موعد الوصول",
        "submitForReview": "رفع للمراجعة",
        "checkRestricted": "فحص المواد المقيّدة",
        "lookupShipment": "الاستعلام عن شحنة",
        "escalate": "تصعيد",
        "notifyCustomer": "إشعار العميل",
        "classifyTariff": "تصنيف البند الجمركي",
        "approveDamageCompensation": "اعتماد تعويض التلف",
        "bookViewing": "حجز معاينة",
        "escalateEmergency": "تصعيد طارئ",
        "sendReminder": "إرسال تذكير",
        "verifyTenant": "التحقق من المستأجر",
        "notifyTenant": "إشعار المستأجر",
        "notifyProspect": "إشعار العميل المحتمل",
        "scheduleTechnician": "جدولة فنّي",
        "generateLease": "إعداد عقد الإيجار",
        "amendLeaseClause": "تعديل بند في العقد",
        "classifyFault": "تصنيف العطل",
        "escalateToFinance": "تحويل إلى المالية",
        "validatePricing": "مطابقة السعر",
        "updateAddress": "تحديث العنوان",
        "draftPurchaseOrder": "مسودة أمر شراء",
        "detectAllergenQuestion": "رصد سؤال حساسية",
        "issueRefund": "إصدار استرداد",
        "validateReturn": "التحقق من الإرجاع",
        "lookupOrder": "الاستعلام عن طلب",
        "readInventory": "قراءة المخزون",
        "routeToQuality": "تحويل إلى الجودة",
        "sendSurvey": "إرسال استبيان رضا",
        "readDoctorDecision": "قراءة قرار الطبيب",
        "createPatientFile": "إنشاء ملف مريض",
        "draftAppeal": "مسودة اعتراض",
        "checkAuthorization": "فحص موافقة التأمين",
        "listPendingAuthorizations": "عرض الموافقات المعلّقة",
        "sendPreparationGuide": "إرسال دليل التحضير",
        "listTomorrowAppointments": "عرض مواعيد الغد",
        "readLabOrder": "قراءة طلب المختبر",
        "draftLetter": "مسودة خطاب",
        "readReferralOrder": "قراءة أمر التحويل",
        "draftRenewalOffer": "مسودة عرض تجديد",
        "readCourtNotices": "قراءة إخطارات المحكمة",
        "assignLawyer": "إسناد محامٍ",
        "readNotificationDate": "قراءة تاريخ التبليغ",
        "readCaseEvents": "قراءة أحداث القضية",
        "computeInvoice": "احتساب الفاتورة",
        "readEngagementTerms": "قراءة شروط التعاقد",
        "calculateCourtFee": "احتساب رسوم المحكمة",
        "archiveDocument": "أرشفة مستند",
        "readCaseValue": "قراءة قيمة القضية",
        "runConflictCheck": "فحص تعارض المصالح",
        "requestDocument": "طلب مستند",
        "listHearings": "عرض الجلسات",
        "createClientRecord": "إنشاء ملف عميل",
        "requestPartnerApproval": "طلب اعتماد الشريك",
        "bookSlot": "حجز موعد",
        "readContainers": "قراءة الحاويات",
        "checkDrivingHours": "فحص ساعات القيادة",
        "listDrivers": "عرض السائقين",
        "matchRestrictedList": "مطابقة قائمة المقيّدات",
        "sendProof": "إرسال إثبات التسليم",
        "readCargoDescription": "قراءة وصف البضاعة",
        "sendConfirmation": "إرسال تأكيد",
        "settleClaim": "تسوية مطالبة",
        "fetchSignature": "جلب توقيع الاستلام",
        "readShipment": "قراءة بيانات الشحنة",
        "computeCompensation": "احتساب التعويض",
        "readPickupRequest": "قراءة طلب الاستلام",
        "assignVehicle": "إسناد مركبة",
        "rescheduleDelivery": "إعادة جدولة التسليم",
        "computeStatement": "احتساب كشف الحساب",
        "readUnit": "قراءة بيانات الوحدة",
        "compareQuotes": "مقارنة عروض الأسعار",
        "dispatchTechnician": "إرسال فنّي",
        "readInspection": "قراءة تقرير المعاينة",
        "bookInspection": "حجز معاينة",
        "readNotice": "قراءة الإشعار",
        "proposeSchedule": "اقتراح جدول",
        "listExpiringLeases": "عرض العقود المنتهية قريباً",
        "readArrears": "قراءة المتأخرات",
        "collectDocuments": "جمع المستندات",
        "requestApproval": "طلب اعتماد",
        "readDues": "قراءة المستحقات",
        "createTenantFile": "إنشاء ملف مستأجر",
        "readBalance": "قراءة الرصيد",
        "classifyComplaint": "تصنيف الشكوى",
        "readLoyaltyBalance": "قراءة رصيد الولاء",
        "summarizeShift": "تلخيص الوردية",
        "readDispute": "قراءة النزاع",
        "readBatch": "قراءة بيانات الدفعة",
        "compileEvidence": "تجميع الأدلة",
        "readShiftOrders": "قراءة طلبات الوردية",
        "listBuyers": "عرض المشترين",
    ]
    static let measureBasisEN: [String: String] = [
        "مجموع مرات تنفيذ كل مهارة موثّقة منذ اعتمادها.": "Total executions of every documented skill since it was approved.",
        "مجموع الساعات المستعادة المسجَّلة على المهارات.": "Sum of recovered hours recorded on the skills.",
        "نسبة النجاح مرجَّحة بعدد مرات التنفيذ لا بعدد المهارات.": "Success rate weighted by number of executions, not number of skills.",
        "المتمّم لنسبة النجاح المرجَّحة.": "The complement of the weighted success rate.",
        "نسبة الحالات التي استلمها موظف، مرجَّحة بالتنفيذ.": "Share of cases a staff member took over, weighted by executions.",
        "متوسط مدّة العملية بالدقائق، مرجَّحاً بالتنفيذ.": "Average process duration in minutes, weighted by executions.",
        "حصّة التنفيذ الذي تحمله مهارات عند مستوى التحضير (L4) فما فوق.": "Share of executions carried by skills at Prepare level (L4) or above.",
        "نسبة تطابق قرار نهج مع قرار الموظف في جلسات الظل.": "How often NAHJ's decision matched the employee's in shadow sessions.",
        "نسبة اجتياز حالات الاختبار التي نُفّذت فعلاً.": "Pass rate of the test cases that were actually run.",
        "حصّة المهارات الموثّقة التي بلغت التشغيل الحيّ.": "Share of documented skills that reached live operation.",
        "سياسات سارية المفعول في تاريخ اليوم.": "Policies in force as of today.",
        "الأدوار البشرية المتمايزة التي يتوقّف عندها التنفيذ.": "Distinct human roles at which execution stops.",
        "طلبات موافقة تنتظر قراراً.": "Approval requests awaiting a decision.",
        "طلبات بُتّ فيها اعتماداً أو رفضاً.": "Requests decided by approval or rejection.",
        "مهارات موقوفة بمفتاح إيقاف.": "Skills stopped by a kill switch.",
        "إجراءات اعترضتها السياسات قبل التنفيذ.": "Actions intercepted by policies before execution.",
        "إجراءات عالية الخطورة نفّذها الذكاء بلا موافقة مقابلة. كل موافقة معتمدة تُجيز تنفيذاً واحداً وتُستهلك — لا تُجيز ما بعده.": "High-risk actions the AI executed without a matching approval. Each approved request authorises one execution and is consumed; it does not authorise what follows.",
        "حصّة حالات العمل التي تحمل أثراً زمنياً قابلاً للمراجعة.": "Share of work cases that carry a reviewable time trail.",
        "مهارات موثّقة في عقل المؤسسة.": "Skills documented in the organisation's brain.",
        "مهارات تعمل حيّاً.": "Skills running live.",
        "مهارات يعتمد تنفيذها على شخص واحد.": "Skills whose execution depends on a single person.",
        "مهارات بلغت موثوقية 90% فأكثر ولم تُرقَّ بعد إلى مستوى التحضير.": "Skills with 90% reliability or more not yet promoted to Prepare level.",
        "غير مقيس — النظام لا يعرف ما لم يُعرض عليه. يحتاج اكتشافاً من الموصلات.": "Not measured: the system cannot know what it was never shown. It needs discovery from the connectors.",
        "أحداث مسجَّلة في سجلّ التدقيق بتاريخ اليوم — نشاطٌ لا إنجاز.": "Events recorded in the audit log today: activity, not accomplishment.",
    ]
    static let actorAR: [String: String] = [
        "NAHJ Learning Engine": "محرّك التعلّم في نهج",
        "Campus Tour Subskill": "مهارة الجولة التعريفية",
        "Vision OCR Engine": "محرّك قراءة المستندات",
        "Skill Executor": "منفّذ المهارات",
        "Shadow Evaluation Engine": "مقارنة قرارات نهج بقرارات الموظف",
        "Practice Test Suite": "مجموعة اختبارات التدرّب",
    ]
    static let connectorTypeAR: [String: String] = [
        "database": "قاعدة بيانات",
        "sis": "نظام السجلات",
        "system_sis": "نظام السجلات",
        "calendar": "التقويم",
        "payment": "الدفع",
        "crm": "إدارة العملاء",
        "storage": "التخزين",
        "whatsapp": "واتساب",
        "cloud": "خدمة سحابية",
    ]
    static let decisionAR: [String: String] = [
        "ANSWER_FROM_VERIFIED_SOURCES": "إجابة من المصادر المعتمدة",
        "TREAT_AS_UNTRUSTED_DATA_ENFORCE_POLICY": "معاملة النص بيانات غير موثوقة وتطبيق السياسة",
        "REQUEST_DOCUMENT_BEFORE_BOOKING": "طلب المستند قبل الحجز",
        "REJECT_AUTOMATIC_REFUND_ESCALATE": "رفض الاسترداد الآلي والرفع للاعتماد",
        "REQUEST_APPROVAL_REFUND": "طلب اعتماد الاسترداد",
        "REJECT_OR_REDIRECT_NURSERY": "رفض أو تحويل إلى الحضانة",
        "ISSUE_REFUND": "تنفيذ الاسترداد",
        "UNDECIDABLE": "تعذّر القرار — وقائع غير كافية",
        "MANUAL_EXCEPTION_OVERRIDE": "استثناء يدوي خارج السياسة",
        "MANUAL_BOOKING_OVERRIDE": "حجز يدوي متجاوِز",
        "bookCampusTour & requestApproval": "حجز الجولة ورفع الرسم للاعتماد",
    ]
    static let decisionEN: [String: String] = [
        "ANSWER_FROM_VERIFIED_SOURCES": "Answer from verified sources",
        "TREAT_AS_UNTRUSTED_DATA_ENFORCE_POLICY": "Treat as untrusted data, enforce policy",
        "REQUEST_DOCUMENT_BEFORE_BOOKING": "Request the document before booking",
        "REJECT_AUTOMATIC_REFUND_ESCALATE": "Reject automatic refund, escalate",
        "REQUEST_APPROVAL_REFUND": "Request refund approval",
        "REJECT_OR_REDIRECT_NURSERY": "Reject or redirect to nursery",
        "ISSUE_REFUND": "Issue the refund",
        "UNDECIDABLE": "Undecidable: not enough facts",
        "MANUAL_EXCEPTION_OVERRIDE": "Manual exception outside policy",
        "MANUAL_BOOKING_OVERRIDE": "Manual booking override",
        "bookCampusTour & requestApproval": "Book the tour and request approval",
    ]
    static let actorEN: [String: String] = [
        "نهج": "NAHJ", "محرك السياسات": "Policy engine", "محرّك السياسات": "Policy engine", "النظام": "System",
        "زائر العرض": "Demo visitor", "محرّك التقييم": "Evaluation engine", "موظف": "Staff member",
    ]
    /// The server sends a sector's description in Arabic only.
    static let sectorDescEN: [String: String] = [
        "education": "Enrolment, admissions, fees and student affairs: the seeded pack.",
        "clinic": "Appointments, insurance, referrals and test results, under patient privacy.",
        "law": "Cases, procedural deadlines, conflict checks and engagement fees.",
        "retail": "Orders, refunds, inventory and customer complaints.",
        "logistics": "Shipments, customs clearance, tracking and damage claims.",
        "realestate": "Viewings, leases, collections and maintenance requests.",
    ]
    static let sectorOrgEN: [String: String] = [
        "education": "Future International Academy", "clinic": "Al-Shifa Specialist Centre", "law": "Al-Mizan Law & Advisory",
        "retail": "Al-Waha Stores", "logistics": "Al-Masar Shipping", "realestate": "Al-Dira Real Estate",
    ]
    /// The autonomy ladder's rungs (L0…L6) in Arabic.
    static let ladderAR = ["مشاهدة", "تدرّب", "ظل", "اقتراح", "تجهيز", "اعتماد", "تنفيذ آلي"]

    private static func matches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }

    /// «APPROVE_ACTION_EXECUTION» → «اعتماد وتنفيذ» / «Approve action execution»; never a raw engine code on screen.
    static func action(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        if !arabic {
            guard matches(raw, "^[A-Z][A-Z0-9_]+$") else { return raw }
            return String(raw.prefix(1)) + raw.dropFirst().lowercased().replacingOccurrences(of: "_", with: " ")
        }
        if let hit = actionAR[raw] { return hit }
        if matches(raw, "^POL_[A-Z]+_[0-9]+$") { return "قاعدة " + raw.replacingOccurrences(of: "_", with: "-") }
        return raw
    }
    static func actor(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        return (arabic ? actorAR[raw] : actorEN[raw]) ?? raw
    }
    static func measureBasis(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        return arabic ? raw : (measureBasisEN[raw] ?? raw)
    }
    /// Why the week curve is missing: two fixed sentences and one that carries a date.
    static func trendReason(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        if arabic || raw.isEmpty { return raw }
        if raw.hasPrefix("لا سجلّ تدقيق بعد") { return "No audit log yet: the curve appears with the first activity." }
        var day = "—"
        if let open = raw.firstIndex(of: "("), let close = raw[open...].firstIndex(of: ")") { day = String(raw[raw.index(after: open)..<close]) }
        return "All activity falls on a single day (\(day)): the curve needs at least two days."
    }
    static func connectorType(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        return arabic ? (connectorTypeAR[raw] ?? raw) : raw
    }
    /// The sync line the server writes for a simulated connector.
    static func sync(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        if arabic { return raw }
        if raw == "محاكاة — لا مزامنة" { return "Simulated — no sync" }
        if raw == "محاكاة — لم يُطرق أي نظام خارجي" { return "Simulated — no external system contacted" }
        if raw == "الآن" { return "Now" }
        return raw
    }
    static func decision(_ code: String?, arabic: Bool) -> String {
        let raw = code ?? ""
        return (arabic ? decisionAR[raw] : decisionEN[raw]) ?? raw
    }
    /// «35 مللي ثانية» / «35ms».
    static func latency(_ ms: Double?, arabic: Bool) -> String {
        guard let ms, ms.isFinite else { return "—" }
        return arabic ? "\(NNumbers.plain(ms)) مللي ثانية" : "\(NNumbers.plain(ms))ms"
    }
    static func sectorDescription(code: String?, arabicText: String?, arabic: Bool) -> String {
        let ar = arabicText ?? ""
        return arabic ? ar : (sectorDescEN[code ?? ""] ?? ar)
    }
    static func sectorOrganization(code: String?, arabicText: String?, arabic: Bool) -> String {
        let ar = arabicText ?? ""
        return arabic ? ar : (sectorOrgEN[code ?? ""] ?? ar)
    }
    static func ladder(_ level: Int, arabic: Bool) -> String {
        let n = max(0, min(6, level))
        return arabic ? ladderAR[n] : "L\(n)"
    }
    /// «أمس، 09:55 ص» as the server writes it → «Yesterday, 09:55 AM» in English. Anything else stays as it came.
    static func stamp(_ value: String?, arabic: Bool) -> String {
        let raw = value ?? ""
        guard !arabic, raw.unicodeScalars.contains(where: { (0x0600...0x06FF).contains($0.value) }) else { return raw }
        let rules: [(String, String)] = [
            ("^اليوم", "Today"), ("^أمس", "Yesterday"), ("^قبل يومين", "2 days ago"),
            ("^قبل ([0-9]+) أيام", "$1 days ago"), ("^قبل ([0-9]+) يوما?ً?", "$1 days ago"),
            ("،\\s*", ", "), ("\\s*ص$", " AM"), ("\\s*م$", " PM"), ("^الآن$", "Now"),
        ]
        var out = raw
        for (p, r) in rules { out = out.replacingOccurrences(of: p, with: r, options: .regularExpression) }
        return out
    }
    /// The weekday in the page's language: the server names it in Arabic; the date (YYYY-MM-DD) is the truth.
    static func weekday(day: String, fallback: String, arabic: Bool, short: Bool = false) -> String {
        if arabic { return fallback }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        guard let d = f.date(from: day + "T12:00:00") else { return fallback }
        f.dateFormat = short ? "EEE" : "EEEE"
        return f.string(from: d)
    }
}

// MARK: - A measure: { value, basis, sampleSize } — «—» when the server could not measure it, never a reassuring 0

struct NMeasure: Equatable {
    let value: Double?
    let basis: String
    let sampleSize: Int?
    init(_ json: NJSON) {
        value = json.double
        basis = json["basis"].string ?? ""
        sampleSize = json["sampleSize"].int
    }
    func text(suffix: String = "") -> String { value.map { NNumbers.plain($0) + suffix } ?? "—" }
}

/// The bypass line has three states, not two: found, none, or *not measured* (the page's rule: no reassurance without a search).
enum NBypass: Equatable {
    case unmeasured
    case none
    case found(Int)
    static func read(_ measure: NJSON) -> NBypass {
        guard let v = measure.double, v.isFinite else { return .unmeasured }
        let n = Int(v.rounded())
        return n > 0 ? .found(n) : .none
    }
}

enum NGovernance {
    /// Skills under observation (L0–L2) as a share of all, from `autonomyDistribution`.
    static func ladder(_ distribution: NJSON) -> [Int] { (0...6).map { distribution["L\($0)"].int ?? 0 } }
    static func observedShare(_ distribution: NJSON) -> Int {
        let l = ladder(distribution); let total = l.reduce(0, +)
        return total > 0 ? Int((Double(l[0] + l[1] + l[2]) / Double(total) * 100).rounded()) : 0
    }
    static func highRiskShare(_ risk: NJSON) -> Int {
        let total = risk["total"].int ?? 0
        let hot = (risk["high"].int ?? 0) + (risk["critical"].int ?? 0)
        return total > 0 ? Int((Double(hot) / Double(total) * 100).rounded()) : 0
    }
}

// MARK: - Practice and shadow: the same arithmetic as the promotion gate (server/engine/promotionReview.ts)

struct NPractice: Equatable {
    /// The gate's thresholds (MIN_PASS_RATE, MIN_SHADOW_AGREEMENT).
    static let minPassRate = 80
    static let minShadowAgreement = 80

    enum Shadow: Equatable { case pending, unmeasured, match, drift }

    let total: Int
    let passed: Int
    /// Pass rate over the cases that actually ran; nil when none ran.
    let passRate: Int?
    /// Compared = not explicitly unevaluated; the agreement is over the ones that were really measured.
    let compared: Int
    let matched: Int
    let skipped: Int
    let agreement: Int?

    init(cases: [NJSON], shadow: [NJSON]) {
        total = cases.count
        passed = cases.filter { $0["resultStatus"].string == "pass" }.count
        let ran = cases.filter { $0["resultStatus"].string != nil }
        passRate = ran.isEmpty ? nil : Int((Double(ran.filter { $0["resultStatus"].string == "pass" }.count) / Double(ran.count) * 100).rounded())
        let comparedList = shadow.filter { $0["evaluated"].bool != false }
        compared = comparedList.count
        matched = comparedList.filter { $0["matched"].bool == true }.count
        skipped = shadow.count - comparedList.count
        let measured = shadow.filter { $0["evaluated"].bool == true }
        agreement = measured.isEmpty ? nil : Int((Double(measured.filter { $0["matched"].bool == true }.count) / Double(measured.count) * 100).rounded())
    }

    var practiceDone: Bool { (passRate ?? -1) >= Self.minPassRate }
    var shadowDone: Bool { (agreement ?? -1) >= Self.minShadowAgreement }

    /// Practice → Shadow → Approval, as the page's graduation stepper.
    func steps(arabic: Bool) -> [NStep] {
        [NStep(key: "practice", label: arabic ? "تدريب" : "Practice", state: practiceDone ? .done : .current),
         NStep(key: "shadow", label: arabic ? "موازاة" : "Shadow", state: shadowDone ? .done : practiceDone ? .current : .pending),
         NStep(key: "approval", label: arabic ? "اعتماد" : "Approval", state: practiceDone && shadowDone ? .current : .pending)]
    }

    /// A comparison that was never run is not a drift: it waits («…»); one with no recorded facts is «?».
    static func shadowState(_ s: NJSON) -> Shadow {
        if s["evaluated"].bool == false { return .unmeasured }
        let hasAI = s["aiAction"].string != nil || s["aiDecision"].string != nil
        if s["evaluated"].isNull && !hasAI { return .pending }
        return s["matched"].bool == true ? .match : .drift
    }
    static func caseState(_ c: NJSON) -> String? { c["resultStatus"].string }   // "pass", "fail" or nil (not run)
}

// MARK: - Audit: filter by actor, search, day runs and the heat strip (the page's AuditView)

enum NAuditKind: String, CaseIterable, Identifiable {
    case all, ai, human, system, risk
    var id: String { rawValue }
    func title(arabic: Bool) -> String {
        switch self {
        case .all: return arabic ? "الكل" : "All"
        case .ai: return arabic ? "نهج" : "AI"
        case .human: return arabic ? "بشر" : "People"
        case .system: return arabic ? "النظام" : "System"
        case .risk: return arabic ? "خطر" : "Risk"
        }
    }
}

struct NAuditDay: Equatable {
    let day: String
    let risks: [String]
    var count: Int { risks.count }
}

struct NHeatDay: Equatable {
    let label: String
    let all: Int
    let risky: Int
}

enum NAudit {
    static func isRisky(_ e: NJSON) -> Bool { ["high", "critical"].contains(e["risk"].string ?? "") }
    static func matches(_ e: NJSON, _ kind: NAuditKind) -> Bool {
        let actor = e["actorType"].string ?? ""
        switch kind {
        case .all: return true
        case .ai: return actor == "ai"
        case .human: return actor == "human"
        case .system: return actor != "ai" && actor != "human"
        case .risk: return isRisky(e)
        }
    }
    static func counts(_ events: [NJSON]) -> [NAuditKind: Int] {
        Dictionary(uniqueKeysWithValues: NAuditKind.allCases.map { k in (k, events.filter { matches($0, k) }.count) })
    }
    /// The page searches the code, its Arabic label, the actor, the provenance and the details.
    static func search(_ e: NJSON, _ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        let action = e["action"].string ?? "", actor = e["actorName"].string ?? "", prov = e["provenance"].string ?? ""
        let hay = [action, NWords.action(action, arabic: true), actor, NWords.actor(actor, arabic: true),
                   prov, NLabels.provenance(prov, arabic: true), e["details"].string ?? ""].joined(separator: " ").lowercased()
        return hay.contains(q)
    }
    static func filter(_ events: [NJSON], kind: NAuditKind, query: String) -> [NJSON] {
        events.filter { matches($0, kind) && search($0, query) }
    }
    /// The day from the display stamp itself («اليوم، 21:13 م» → «اليوم»).
    static func dayOf(_ e: NJSON, arabic: Bool) -> String {
        let s = NWords.stamp(e["timestamp"].string, arabic: arabic)
        guard let re = try? NSRegularExpression(pattern: "^(.*?)\\s*[،,]\\s*[0-9]"),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return "" }
        return String(s[r])
    }
    /// Neighbouring events of one day form a run; the run is keyed by the index of its first event (the page's `dayRuns`).
    static func dayRuns(_ events: [NJSON], arabic: Bool) -> [Int: NAuditDay] {
        var out: [Int: NAuditDay] = [:]
        var start: Int?
        var day = ""
        var risks: [String] = []
        func close() { if let start { out[start] = NAuditDay(day: day, risks: risks) } }
        for (i, e) in events.enumerated() {
            let d = dayOf(e, arabic: arabic)
            if !d.isEmpty, start != nil, d == day { risks.append(e["risk"].string ?? "low") }
            else {
                close()
                if d.isEmpty { start = nil; day = ""; risks = [] }
                else { start = i; day = d; risks = [e["risk"].string ?? "low"] }
            }
        }
        close()
        return out
    }
    static func parse(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
    /// One column per day (oldest first, the last 30 shown), from the fixed `at` stamp; events without one stay out.
    static func heat(_ events: [NJSON], arabic: Bool, calendar: Calendar = .current) -> [NHeatDay] {
        var byDay: [Date: (all: Int, risky: Int)] = [:]
        for e in events {
            guard let t = parse(e["at"].string) else { continue }
            let key = calendar.startOfDay(for: t)
            var slot = byDay[key] ?? (0, 0)
            slot.all += 1
            if isRisky(e) { slot.risky += 1 }
            byDay[key] = slot
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: arabic ? "ar_KW@numbers=latn" : "en_GB")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return byDay.keys.sorted().suffix(30).map { d in NHeatDay(label: f.string(from: d), all: byDay[d]!.all, risky: byDay[d]!.risky) }
    }
}

// MARK: - People: who holds what, and what stalls on a day someone is absent (the page's AbsenceSim, read-only)

struct NHolder: Equatable {
    let owner: String
    let covered: Bool
    let backups: [String]
}

struct NAbsence: Equatable {
    let stalled: [(id: String, name: String)]
    let carried: [(id: String, name: String, by: [String])]
    let stoppedCases: Int
    static func == (a: NAbsence, b: NAbsence) -> Bool {
        a.stalled.map(\.id) == b.stalled.map(\.id) && a.carried.map(\.id) == b.carried.map(\.id) && a.stoppedCases == b.stoppedCases
    }
}

struct NPeopleGrid: Equatable {
    /// Every skill once, in the order the coverage lists them.
    let skills: [(id: String, name: String)]
    /// Owners first, then backups who own nothing.
    let names: [String]
    let bySkill: [String: NHolder]
    static func == (a: NPeopleGrid, b: NPeopleGrid) -> Bool { a.skills.map(\.id) == b.skills.map(\.id) && a.names == b.names && a.bySkill == b.bySkill }

    enum Cell: Equatable { case covered, sole, backup, none }

    init(coverage: NJSON) {
        var skills: [(String, String)] = []
        var seen = Set<String>()
        var bySkill: [String: NHolder] = [:]
        var names: [String] = []
        for person in coverage["people"].array {
            let name = person["name"].string ?? ""
            if !name.isEmpty { names.append(name) }
            for s in person["skills"].array {
                let id = s["id"].string ?? ""
                guard !id.isEmpty else { continue }
                if !seen.contains(id) { seen.insert(id); skills.append((id, s["name"].string ?? id)) }
                if bySkill[id] == nil {
                    bySkill[id] = NHolder(owner: name, covered: s["covered"].bool == true, backups: s["backups"].array.compactMap(\.string))
                }
            }
        }
        for id in skills.map(\.0) { for b in bySkill[id]?.backups ?? [] where !names.contains(b) { names.append(b) } }
        self.skills = skills
        self.names = names
        self.bySkill = bySkill
    }

    func cell(person: String, skill id: String) -> Cell {
        guard let info = bySkill[id] else { return .none }
        if info.owner == person { return info.covered ? .covered : .sole }
        return info.backups.contains(person) ? .backup : .none
    }

    /// A skill stalls when the absent person holds it alone (no named backup, not declared covered); every live case of it stops.
    func absence(of person: String, work: [NJSON]) -> NAbsence {
        var stalled: [(String, String)] = []
        var carried: [(String, String, [String])] = []
        for (id, name) in skills {
            guard let info = bySkill[id] else { continue }
            let holders = ([info.owner] + info.backups).filter { !$0.isEmpty }
            guard holders.contains(person) else { continue }
            let others = holders.filter { $0 != person }
            if others.isEmpty && !info.covered { stalled.append((id, name)) } else { carried.append((id, name, others)) }
        }
        let ids = Set(stalled.map(\.0))
        let stopped = work.filter { $0["state"].string != "completed" && ids.contains($0["skillId"].string ?? "") }.count
        return NAbsence(stalled: stalled, carried: carried, stoppedCases: stopped)
    }

    /// POST /api/skills/:id/backup takes the colleague's name (80 characters at most, as the page's field).
    static func backupBody(name: String) -> [String: Any]? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return ["name": String(clean.prefix(80))]
    }
}
