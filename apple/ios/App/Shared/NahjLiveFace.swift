import Foundation

// What NAHJ's one Live Activity SAYS, as plain values: one face per state and moment in time, for every surface (Lock Screen, the
// island, Always-On, Smart Stack). The widget draws a face (NahjLiveFaceView.swift) and the gallery draws the same face, so the
// pictures show what ships. Foundation and the kit's `LiveFreshness` only: the unit tests run the file that ships.
//
// A locked phone is read by anyone who picks it up, so everything a face can say is in this file (`vocabulary`): a fixed phrase,
// a count, a risk word, a general kind from a closed list, a clock the system runs, a language. Never a case, a skill's or a
// person's name, a reason, an action's wording, an amount or a free text.

struct NahjLiveFace: Equatable {
    enum Tone: Equatable { case calm, attention, urgent, done, muted }
    enum Hero: Equatable {
        /// A count (Latin digits), or «—» when it is too old to show at all.
        case number(String)
        /// A clock the system keeps running by itself from this date (`Text(since, style: .timer)`): it is never a frozen number.
        case timer(Date)
        /// A status word («استؤنف العمل»): never `0:00`.
        case word(String)
    }
    enum Compact: Equatable { case text(String), glyph(String) }

    var moment: NahjMoment
    var title: String
    /// Small words before the hero.
    var caption: String?
    var hero: Hero
    /// A small line under the hero.
    var foot: String?
    /// For «approvals»: how long the oldest has waited (a running clock).
    var footTimer: Date?
    /// One more small badge (the kind of the top request).
    var flag: String?
    /// One word for a state a colour shows, so colour never carries it alone («خطورة عالية», «عاجل»).
    var stateWord: String?
    var tone: Tone
    var symbol: String
    /// «و2 غيرها».
    var chip: String?
    /// Its reading is older than its stale date: the hero is said to be old, never drawn as current.
    var old: Bool
    var compact: Compact
    /// A final card (a result): no hide button, it leaves by itself.
    var isFinal: Bool
    /// The screen «افتح» goes to (`NahjSection`), or `review` for «راجِع الآن».
    var destination: String
    var top: String?
    var arabic: Bool

    /// A stale approval opens the general screen to refresh before selecting a request.
    var offersReview: Bool { destination == "review" && !old }

    func spoken() -> String {
        var parts: [String?] = [title, caption]
        switch hero {
        case let .number(n): parts.append(n)
        case let .word(w): parts.append(w)
        case .timer: break
        }
        parts += [foot, flag, stateWord, chip]
        return LiveSentence.join(parts.compactMap { $0 }.filter { !$0.isEmpty }, english: !arabic)
    }

    // MARK: Words

    enum Words {
        static func pick(_ arabic: Bool, _ ar: String, _ en: String) -> String { arabic ? ar : en }
        static func open(_ arabic: Bool) -> String { pick(arabic, "افتح", "Open") }
        static func hide(_ arabic: Bool) -> String { pick(arabic, "إخفاء", "Hide") }
        static func chip(_ others: Int, arabic: Bool) -> String? {
            guard others > 0 else { return nil }
            return arabic ? "و\(min(others, 99)) غيرها" : "+\(min(others, 99)) more"
        }
        static func title(_ m: NahjMoment, arabic: Bool) -> String {
            switch m {
            case .emergency: return pick(arabic, "الإيقاف الطارئ", "Emergency stop")
            case .approvals: return pick(arabic, "اعتمادات تنتظرك", "Approvals waiting")
            case .escalated: return pick(arabic, "مهام مصعّدة", "Escalated tasks")
            case .connector: return pick(arabic, "موصل متعثر", "Connector in trouble")
            case .training: return pick(arabic, "مهارات جاهزة للترقية", "Skills ready to promote")
            case .request: return pick(arabic, "طلبك", "Your request")
            case .teaching: return pick(arabic, "جلسة تعليم", "Teaching session")
            }
        }
        static func symbol(_ m: NahjMoment) -> String {
            switch m {
            case .emergency: return "exclamationmark.octagon.fill"
            case .approvals: return "checkmark.seal.fill"
            case .escalated: return "arrow.up.forward.circle.fill"
            case .connector: return "wifi.exclamationmark"
            case .training: return "graduationcap.fill"
            case .request: return "hourglass"
            case .teaching: return "record.circle"
            }
        }
        /// The screen each moment opens (`NahjSection`).
        static func destination(_ m: NahjMoment) -> String {
            switch m {
            case .emergency: return "control"
            case .approvals: return "review"
            case .escalated: return "work"
            case .connector: return "connections"
            case .training: return "skills"
            case .request: return "today"
            case .teaching: return "learn"
            }
        }
        /// Arabic counted nouns: 1 and 2 are the dual forms, 3 to 10 the plural, 11 and more the singular after the number.
        static func skillsStopped(_ n: Int, arabic: Bool) -> String {
            guard arabic else { return n == 1 ? "1 skill stopped" : "\(n) skills stopped" }
            switch n {
            case 1: return "أُوقفت مهارة واحدة"
            case 2: return "أُوقفت مهارتان"
            case 3...10: return "أُوقفت \(n) مهارات"
            default: return "أُوقفت \(n) مهارة"
            }
        }
        static func requests(_ n: Int, arabic: Bool) -> String {
            guard arabic else { return "\(n) requests" }
            switch n {
            case 2: return "طلبان"
            case 3...10: return "\(n) طلبات"
            default: return "\(n) طلبًا"
            }
        }
        static let oldWord = ("قراءة قديمة", "Old reading")
        static let refreshWord = ("افتح نهج للتحديث", "Open NAHJ to refresh")
    }

    // MARK: Building a face

    /// - `staleDate`: the card's stale date when known (a count older than it is drawn as old, and much older not at all).
    /// - `stale`: what a widget gets from the system (`context.isStale`).
    static func make(state s: NahjLiveState, now: Date, staleDate: Date? = nil, stale: Bool = false) -> NahjLiveFace {
        let ar = s.arabic
        let w = Words.pick
        let moment = NahjMoment(rawValue: s.moment ?? "approvals") ?? .approvals
        var freshness = LiveFreshness.display(staleDate: staleDate, now: now)
        if stale, freshness == .fresh { freshness = .old }
        let old = freshness != .fresh
        let chip = Words.chip(s.others ?? 0, arabic: ar)
        let isFinal = (s.stage ?? "waiting") != "waiting"
        let n = s.n ?? s.pending

        func count(_ value: Int) -> String { freshness == .hidden ? "—" : String(value) }
        func face(caption: String?, hero: Hero, foot: String? = nil, footTimer: Date? = nil, flag: String? = nil, state: String? = nil,
                  tone: Tone, symbol: String? = nil, compact: Compact, title: String? = nil, final: Bool = false) -> NahjLiveFace {
            NahjLiveFace(moment: moment, title: title ?? Words.title(moment, arabic: ar), caption: caption, hero: hero, foot: foot, footTimer: footTimer,
                         flag: flag, stateWord: state, tone: old && !final ? .muted : tone, symbol: symbol ?? Words.symbol(moment), chip: old && !final ? nil : chip,
                         old: old && !final, compact: compact, isFinal: final, destination: Words.destination(moment), top: s.top, arabic: ar)
        }

        // A reading older than its stale date says so and shows no number or clock as current (a clock would go on ticking for
        // something that may have ended). A final card is a one-off fact about the past: it is never «old».
        if old, !isFinal {
            return face(caption: nil, hero: .word(w(ar, Words.oldWord.0, Words.oldWord.1)), foot: w(ar, Words.refreshWord.0, Words.refreshWord.1),
                        tone: .muted, symbol: "clock.badge.exclamationmark", compact: .glyph("clock.badge.exclamationmark"),
                        title: moment == .approvals ? w(ar, "اعتمادات تنتظرك", "Approvals waiting") : nil)
        }

        switch moment {
        case .approvals:
            let risk = s.risk
            let tone: Tone = risk >= 3 ? .urgent : (risk == 2 ? .attention : .calm)
            let kind = NahjLiveWords.kind(s.kind, arabic: ar)
            return face(caption: nil, hero: .number(count(s.pending)), foot: s.since != nil ? NahjLiveWords.oldest(arabic: ar) : nil,
                        footTimer: s.since.flatMap { $0 <= now ? $0 : nil }, flag: kind, state: NahjLiveWords.risk(risk, arabic: ar), tone: tone,
                        symbol: risk >= 3 ? "exclamationmark.octagon.fill" : (risk == 2 ? "exclamationmark.triangle.fill" : "checkmark.seal.fill"),
                        compact: .text(count(s.pending)))
        case .emergency:
            if isFinal {
                return face(caption: nil, hero: .word(w(ar, "استؤنف العمل", "Work resumed")), tone: .done, symbol: "checkmark.seal.fill",
                            compact: .glyph("checkmark.seal.fill"), final: true)
            }
            let since = s.since.flatMap { $0 <= now ? $0 : nil }
            return face(caption: since != nil ? w(ar, "منذ", "For") : nil, hero: since.map { .timer($0) } ?? .word(w(ar, "فعّال", "On")),
                        foot: s.n.flatMap { $0 > 0 ? Words.skillsStopped($0, arabic: ar) : nil }, state: w(ar, "عاجل", "Urgent"), tone: .urgent, compact: .glyph("exclamationmark.octagon.fill"),
                        title: w(ar, "الإيقاف الطارئ فعّال", "Emergency stop is on"))
        case .escalated:
            return face(caption: w(ar, "بانتظار متابعتك", "Waiting for your follow-up"), hero: .number(count(n)), tone: .attention, compact: .text(count(n)))
        case .connector:
            return face(caption: nil, hero: .word(w(ar, "متعثر", "In trouble")), foot: w(ar, "افتح نهج لمعرفة السبب", "Open NAHJ to see why"),
                        tone: .attention, compact: .glyph("wifi.exclamationmark"))
        case .training:
            return face(caption: w(ar, "بانتظار قرار الترقية", "Waiting for the promotion decision"), hero: .number(count(n)), tone: .calm, compact: .text(count(n)))
        case .request:
            switch s.stage {
            case "approved":
                return face(caption: nil, hero: .word(w(ar, "اعتُمد طلبك", "Your request was approved")), tone: .done, symbol: "checkmark.circle.fill",
                            compact: .glyph("checkmark.circle.fill"), final: true)
            case "rejected":
                return face(caption: nil, hero: .word(w(ar, "لم يُعتمد طلبك", "Your request was not approved")), tone: .attention, symbol: "xmark.circle.fill",
                            compact: .glyph("xmark.circle.fill"), final: true)
            default:
                let since = s.since.flatMap { $0 <= now ? $0 : nil }
                return face(caption: w(ar, "بانتظار القرار منذ", "Waiting for a decision for"), hero: since.map { .timer($0) } ?? .word(w(ar, "بانتظار القرار", "Waiting for a decision")),
                            flag: n > 1 ? Words.requests(n, arabic: ar) : nil, tone: .calm, compact: .glyph("hourglass"), title: w(ar, "طلبك بانتظار القرار", "Your request is waiting"))
            }
        case .teaching:
            let since = s.since.flatMap { $0 <= now ? $0 : nil }
            return face(caption: since != nil ? w(ar, "مدة الجلسة", "Session so far") : nil, hero: since.map { .timer($0) } ?? .word(w(ar, "تُسجَّل", "Recording")),
                        tone: .calm, compact: .glyph("record.circle"), title: w(ar, "جلسة تعليم تُسجَّل", "Teaching session recording"))
        }
    }

    // MARK: Everything the Lock Screen can say

    /// Every string a face can put on a Lock Screen, in one language: for the privacy review and its test. Numbers are examples (the
    /// digits vary; no other text does).
    static func vocabulary(arabic: Bool, now: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> [String] {
        let ago = now.addingTimeInterval(-2700)
        func state(_ moment: NahjMoment?, n: Int? = nil, risk: Int = 0, kind: String? = nil, stage: String? = nil, others: Int? = nil, since: Date? = nil) -> NahjLiveState {
            NahjLiveState(pending: n ?? 3, since: since, risk: risk, arabic: arabic, kind: kind, top: "x", moment: moment?.rawValue, n: n, others: others, stage: stage)
        }
        var states: [NahjLiveState] = []
        for risk in 0...3 { for kind in ["refund", "money", "records", "external", "other"] { states.append(state(nil, n: 3, risk: risk, kind: kind, others: 2, since: ago)) } }
        states.append(state(nil, n: 1))
        for m in NahjMoment.allCases where m != .approvals {
            for n in [1, 2, 5, 11] { for since in [ago, nil] { states.append(state(m, n: n, others: n == 1 ? nil : 2, since: since)) } }
        }
        for stage in ["resumed", "approved", "rejected"] { states.append(state(stage == "resumed" ? .emergency : .request, n: 1, stage: stage)) }
        var out: [String] = [Words.open(arabic), Words.hide(arabic), NahjLiveWords.review(arabic: arabic)]
        for st in states {
            for (staleDate, stale) in [(Optional<Date>.none, false), (now.addingTimeInterval(-60), false), (now.addingTimeInterval(-3 * 3600), false), (nil, true)] {
                let f = make(state: st, now: now, staleDate: staleDate, stale: stale)
                out += [f.title, f.caption, f.foot, f.flag, f.stateWord, f.chip].compactMap { $0 }
                if case let .word(word) = f.hero { out.append(word) }
            }
        }
        return Array(Set(out)).filter { !$0.isEmpty }.sorted()
    }
}

// MARK: - Phase 10: seasons (charter 4.6) and what does NOT celebrate (charter 4.4)

/// NAHJ's face is its own (green field, amber and rose for risk), so it takes only the two hooks the kit exposes: the tinted/clear
/// style (in the views) and a season's one small symbol (here).
///
/// Celebration: NONE. Charter 4.4 names four happy endings («تم التوصيل», «تم اختبارك», «رجع يعمل», «تم التسليم») and none is a NAHJ
/// moment. NAHJ's cards are about approvals, risk and an emergency stop, so no card here ever plays a moment: not an approved request,
/// not «استؤنف العمل». A test scans the shipped sources and fails if a celebration is ever wired in.
enum NahjLiveBeauty {
    /// The kill flag for seasons: one line, `false`, and no card shows a season. It is a compile-time flag because the card is drawn by
    /// the widget extension, which cannot read the app's settings (no App Group) and whose content state is the server's contract.
    static let seasonsEnabled = true

    /// The season's symbol for this card, or nil. Ramadan only (the kit computes it on the device; NAHJ injects no exam or competition
    /// dates because it holds none). Only a calm or finished card that is not about approvals carries it: an approval, a risk, an
    /// emergency stop or an old reading keeps its card exactly as it is.
    static func season(for face: NahjLiveFace, now: Date, enabled: Bool = seasonsEnabled, timeZone: TimeZone = .current) -> LiveSeasonVisual? {
        guard enabled, !face.old, face.moment != .approvals, face.moment != .emergency, face.tone == .calm || face.tone == .done else { return nil }
        return LiveSeasonVisual.of(LiveSeasonCalendar.current(now: now, windows: LiveSeasonWindows(), timeZone: timeZone))
    }
}
