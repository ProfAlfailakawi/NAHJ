import Foundation

// MARK: - The wrist's words (نهج)
//
// Arabic first, with English; short lines for a glance; Latin digits. Every line here is a fixed word or a number: no case
// title, no contact, no action's own wording, no amount, no person. `NahjWristGuardTests` lists every one of them and fails
// when a new one appears without being added to the privacy list in the pull request and in apple/watch/README.md.

struct NahjWristText {
    let arabic: Bool

    static var current: NahjWristText { NahjWristText(arabic: WatchKitWords.isArabic()) }

    var appName: String { arabic ? "نهج" : "NAHJ" }

    var kit: WatchKitWords {
        WatchKitWords(arabic: arabic, appName: appName, nothingToday: nothing, nothingShort: nothingShort,
                      dayDone: nothing, holiday: nothing)
    }

    // MARK: States

    var nothing: String { arabic ? "لا شيء ينتظرك" : "Nothing needs you" }
    var nothingShort: String { arabic ? "لا شيء" : "Nothing" }
    var waiting: String { arabic ? "افتح نهج على الآيفون" : "Open NAHJ on your iPhone" }
    var waitingDetail: String { arabic ? "تصل قراءتك إلى الساعة بعد أول فتح." : "Your reading comes over after you open it once." }
    var stale: String { arabic ? "قراءة قديمة" : "Old reading" }
    var staleDetail: String { arabic ? "افتح نهج على الآيفون للتحديث." : "Open NAHJ on your iPhone to refresh." }
    var openOnPhone: String { kit.openOnPhone }
    var openPhoneShort: String { kit.openPhoneShort }
    func lastUpdate(_ when: String) -> String { kit.lastUpdate(when) }

    func card(for day: WatchDay, now: Date, zone: TimeZone) -> WatchKitWords.Lines? {
        switch day {
        case .waiting: return .init(title: waiting, detail: waitingDetail, footnote: nil)
        case .stale(let read): return .init(title: stale, detail: staleDetail, footnote: lastUpdate(kit.when(read, now: now, zone: zone)))
        case .empty, .weekend, .finished, .partial: return .init(title: nothing, detail: nil, footnote: nil)
        default: return kit.card(for: day, now: now, zone: zone)
        }
    }

    func shortLine(for day: WatchDay) -> String {
        switch day {
        case .waiting: return openPhoneShort
        case .stale: return stale
        case .empty, .weekend, .finished, .partial: return nothingShort
        default: return kit.shortLine(for: day)
        }
    }

    // MARK: The decider

    /// «بانتظارك: 4» / "Waiting for you: 4" (99+ above 99).
    func waitingFor(_ n: Int) -> String { arabic ? "بانتظارك: \(WatchWaiting.shown(n))" : "Waiting for you: \(WatchWaiting.shown(n))" }
    var waitingTitle: String { arabic ? "بانتظارك" : "Waiting for you" }
    var emergencyOn: String { arabic ? "الإيقاف الطارئ فعّال" : "Emergency stop is on" }
    var emergencyShort: String { arabic ? "إيقاف طارئ" : "Emergency stop" }
    func skillsStopped(_ n: Int) -> String { arabic ? "مهارات موقوفة: \(n)" : "Skills stopped: \(n)" }
    func escalated(_ n: Int) -> String { arabic ? "مهام مصعّدة: \(n)" : "Escalated tasks: \(n)" }
    /// «و3 غيرها على الآيفون».
    func more(_ n: Int) -> String { arabic ? "و\(n) غيرها على الآيفون" : "+\(n) more on the iPhone" }
    var decideOnPhone: String { arabic ? "الاعتماد والرفض من الآيفون فقط" : "Approve or reject on the iPhone only" }

    /// The general kind, from the closed list only.
    func kind(_ key: String) -> String {
        switch key {
        case "refund": return arabic ? "استرداد مالي" : "Refund"
        case "money": return arabic ? "إجراء مالي" : "Financial action"
        case "records": return arabic ? "بيانات وملفات" : "Records"
        case "external": return arabic ? "إرسال خارجي" : "Outbound message"
        default: return arabic ? "إجراء تشغيلي" : "Operation"
        }
    }

    func risk(_ r: Int) -> String {
        switch r {
        case 3: return arabic ? "حرجة" : "Critical"
        case 2: return arabic ? "عالية" : "High"
        case 1: return arabic ? "متوسطة" : "Medium"
        default: return arabic ? "منخفضة" : "Low"
        }
    }

    /// How long a request has waited, short: «25 د» · «3 س» · «2 ي» / "25 min" · "3 h" · "2 d". Under a minute: «الآن».
    func age(_ seconds: TimeInterval) -> String {
        let m = Int(max(seconds, 0) / 60)
        if m < 1 { return arabic ? "الآن" : "now" }
        if m < 60 { return arabic ? "\(m) د" : "\(m) min" }
        let h = m / 60
        if h < 48 { return arabic ? "\(h) س" : "\(h) h" }
        let d = h / 24
        return arabic ? "\(d) ي" : "\(d) d"
    }

    // MARK: The employee

    /// «مهمتي: 60%» / "My task: 60%".
    func myTask(_ percent: Int) -> String { arabic ? "مهمتي: \(percent)%" : "My task: \(percent)%" }
    var myTaskTitle: String { arabic ? "مهمتي" : "My task" }
    var requestTitle: String { arabic ? "طلبك" : "Your request" }

    func stage(_ s: NahjRequestStage) -> String {
        switch s {
        case .waiting: return arabic ? "بانتظار القرار" : "Waiting for a decision"
        case .approved: return arabic ? "اعتُمد" : "Approved"
        case .rejected: return arabic ? "لم يُعتمد" : "Not approved"
        case .none: return arabic ? "لا طلب لك الآن" : "No request of yours now"
        }
    }

    /// The face's one line for an employee: the task's percent when known, else the request's stage.
    func mineLine(percent: Int?, stage s: NahjRequestStage) -> String {
        if let percent { return myTask(percent) }
        switch s {
        case .none: return nothingShort
        default: return arabic ? "طلبك: \(stage(s))" : "Your request: \(stage(s))"
        }
    }

    /// The two stations of the request's track.
    var sent: String { arabic ? "رُفع" : "Sent" }
    var decision: String { arabic ? "القرار" : "Decision" }

    // MARK: Widget gallery

    var faceName: String { arabic ? "نهج" : "NAHJ" }
    var faceDescription: String { arabic ? "عدد ما ينتظر قرارك، أو تقدّم مهمتك." : "How many requests wait for you, or your task's progress." }
    var stackName: String { arabic ? "بانتظارك" : "Waiting for you" }
    var stackDescription: String { arabic ? "تصعد في المجموعة الذكية حين يحتاجك شيء." : "Rises in the Smart Stack when something needs you." }

    /// Every line this file can put on the wrist, in both languages (the numbers are examples). The guard test checks it.
    static func everyLine(arabic: Bool) -> [String] {
        let t = NahjWristText(arabic: arabic)
        var out = [t.appName, t.nothing, t.nothingShort, t.waiting, t.waitingDetail, t.stale, t.staleDetail, t.openOnPhone, t.openPhoneShort,
                   t.waitingFor(4), t.waitingTitle, t.emergencyOn, t.emergencyShort, t.skillsStopped(3), t.escalated(2), t.more(3),
                   t.decideOnPhone, t.myTask(60), t.myTaskTitle, t.requestTitle, t.sent, t.decision,
                   t.faceName, t.faceDescription, t.stackName, t.stackDescription, t.kit.signIn]
        out += NahjWristKind.all.map(t.kind)
        out += (0...3).map(t.risk)
        out += [0, 300, 3 * 3600, 3 * 86400].map { t.age(TimeInterval($0)) }
        out += NahjRequestStage.allCases.map(t.stage)
        out += NahjRequestStage.allCases.map { t.mineLine(percent: nil, stage: $0) }
        return out
    }
}
