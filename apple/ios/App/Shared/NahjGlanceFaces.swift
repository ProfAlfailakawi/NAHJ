import SwiftUI

// MARK: - The widgets' faces, one question each (no WidgetKit, so every state can be drawn in tests)
//
// NahjApprovals: what waits for my decision? NahjNow: what is my work today? NahjQuickAccess: is the automation well?

enum NahjFaceSize: CaseIterable { case small, medium, large }

private struct NahjQuiet: View {
    let symbol: String
    let title: String
    let line: String
    let ink: NahjInk
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(ink.accent)
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ink.ink).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Text(line).font(.caption2).foregroundStyle(ink.muted).multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// No reading, or one too old to show its numbers.
private func nahjQuiet(_ state: NahjGlanceState, deviceEnglish: Bool, ink: NahjInk) -> NahjQuiet {
    let en = state.english ?? deviceEnglish
    let say = { NahjGlanceWords.say($0, $1, en) }
    return state == .signedOut
        ? NahjQuiet(symbol: "person.crop.circle", title: say("سجّل دخولك في نهج", "Sign in to NAHJ"), line: say("افتح التطبيق", "Open the app"), ink: ink)
        : NahjQuiet(symbol: "clock.arrow.circlepath", title: say("القراءة قديمة", "Reading too old"), line: say("افتح نهج للتحديث", "Open NAHJ to refresh"), ink: ink)
}

private struct NahjHead: View {
    let title: String
    let symbol: String
    let state: NahjGlanceState
    let now: Date
    let ink: NahjInk
    /// Small widgets have room for one of the two: an old reading says when, in place of the title.
    var compact = false
    var body: some View {
        HStack(spacing: 4) {
            if !(compact && state.old) {
                Image(systemName: symbol).font(.caption2.weight(.bold))
                Text(title).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
            }
            if case .reading(let g, .old, let at) = state {
                Image(systemName: "clock.arrow.circlepath").font(.caption2)
                Text(NahjGlanceWords.say("آخر تحديث ", "Updated ", g.english) + NahjGlanceWords.stamp(at, now: now, english: g.english))
                    .font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(ink.accent)
    }
}

struct NahjApprovalsFace: View {
    let state: NahjGlanceState
    let now: Date
    var size: NahjFaceSize = .small
    let ink: NahjInk
    var deviceEnglish = false
    var page = 0
    var pager: AnyView? = nil

    static func perPage(_ size: NahjFaceSize) -> Int { size == .large ? 4 : 2 }

    var body: some View {
        Group {
            if let g = state.shown {
                if let a = g.approvals { face(g, a) }
                else {
                    NahjQuiet(symbol: g.hiddenByFocus == true ? "moon.fill" : "checkmark.seal",
                              title: g.hiddenByFocus == true ? NahjGlanceWords.say("مخفية في هذا التركيز", "Hidden in this Focus", g.english)
                                                             : NahjGlanceWords.say("القرار ليس من دورك", "Not yours to decide", g.english),
                              line: NahjGlanceWords.say("افتح نهج", "Open NAHJ", g.english), ink: ink)
                }
            } else { nahjQuiet(state, deviceEnglish: deviceEnglish, ink: ink) }
        }
        .environment(\.layoutDirection, (state.english ?? deviceEnglish) ? .leftToRight : .rightToLeft)
    }

    private func oldestLine(_ g: NahjGlance, _ a: NahjGlanceApprovals) -> String? {
        guard a.n > 0, let age = NahjGlanceWords.age(since: a.since, now: now, english: g.english) else { return nil }
        return NahjGlanceWords.say("الأقدم ", "Oldest ", g.english) + age
    }
    private func riskLabel(_ g: NahjGlance, _ a: NahjGlanceApprovals) -> some View {
        Label(NahjGlanceWords.say("أعلى خطورة: ", "Top risk: ", g.english) + NahjGlanceWords.risk(a.risk, english: g.english),
              systemImage: a.risk >= 2 ? "exclamationmark.triangle.fill" : "shield")
            .font(.caption.weight(.semibold)).foregroundStyle(ink.risk(a.risk)).lineLimit(1).minimumScaleFactor(0.7)
    }
    private func reviewButton(_ g: NahjGlance, _ a: NahjGlanceApprovals) -> some View {
        Link(destination: a.items.first.map { NahjLink.url(NahjApprovalLink.destination($0.id)) } ?? NahjLink.url("today")) {
            Text(NahjGlanceWords.say("راجِع", "Review", g.english)).font(.caption.weight(.bold))
                .padding(.horizontal, 16).padding(.vertical, 6)
                .foregroundStyle(ink.plain ? ink.ink : ink.onAccent)
                .background { if ink.plain { Capsule().strokeBorder(ink.ink.opacity(0.4)) } else { Capsule().fill(ink.accent) } }
        }
    }

    @ViewBuilder private func face(_ g: NahjGlance, _ a: NahjGlanceApprovals) -> some View {
        switch size {
        case .small:
            VStack(spacing: 3) {
                NahjHead(title: NahjGlanceWords.say("الاعتمادات", "Approvals", g.english), symbol: "checkmark.seal", state: state, now: now, ink: ink, compact: true)
                NahjSeal(count: a.n, risk: a.risk, ink: ink).opacity(state.old ? 0.5 : 1)
                Text(a.n == 0 ? NahjGlanceWords.waiting(0, english: g.english) : NahjGlanceWords.risk(a.risk, english: g.english)
                     + (NahjGlanceWords.age(since: a.since, now: now, english: g.english).map { " · " + $0 } ?? ""))
                    .font(.caption.weight(.semibold)).foregroundStyle(a.n == 0 ? ink.ink : ink.risk(a.risk)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: NahjGlanceWords.waiting(a.n, english: g.english)))
        case .medium:
            VStack(alignment: .leading, spacing: 4) {
                NahjHead(title: NahjGlanceWords.say("الاعتمادات", "Approvals", g.english), symbol: "checkmark.seal", state: state, now: now, ink: ink)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(NahjGlanceWords.waiting(a.n, english: g.english)).font(.headline).foregroundStyle(ink.ink).lineLimit(2).minimumScaleFactor(0.8)
                        if a.n > 0 { riskLabel(g, a) }
                        if let line = oldestLine(g, a) { Text(line).font(.caption).foregroundStyle(ink.muted).lineLimit(1) }
                        Spacer(minLength: 0)
                        if a.n > 0 { reviewButton(g, a) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    NahjSeal(count: a.n, risk: a.risk, ink: ink).frame(width: 92).opacity(state.old ? 0.5 : 1)
                }
            }
        case .large:
            let per = Self.perPage(size)
            let rows = NahjApprovalsPage.slice(a.items, page: page, perPage: per)
            VStack(alignment: .leading, spacing: 8) {
                NahjHead(title: NahjGlanceWords.say("الاعتمادات", "Approvals", g.english), symbol: "checkmark.seal", state: state, now: now, ink: ink)
                HStack(spacing: 12) {
                    NahjSeal(count: a.n, risk: a.risk, ink: ink).frame(width: 76, height: 80).opacity(state.old ? 0.5 : 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(NahjGlanceWords.waiting(a.n, english: g.english)).font(.headline).foregroundStyle(ink.ink).lineLimit(2).minimumScaleFactor(0.8)
                        if let line = oldestLine(g, a) { Text(line).font(.caption).foregroundStyle(ink.muted).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    pager
                }
                ForEach(rows) { item in row(g, item) }
                Spacer(minLength: 0)
                Text(NahjGlanceWords.say("القرار من ورقة الطلب داخل نهج فقط.", "Decisions are made only inside NAHJ.", g.english))
                    .font(.caption2).foregroundStyle(ink.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private func row(_ g: NahjGlance, _ item: NahjGlanceItem) -> some View {
        HStack(spacing: 8) {
            NahjSealShape(teeth: 10).stroke(ink.risk(item.risk), lineWidth: 1.5).frame(width: 14, height: 14).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(NahjGlanceWords.kind(item.kind, english: g.english)).font(.subheadline.weight(.semibold)).foregroundStyle(ink.ink).lineLimit(1).privacySensitive()
                Text([NahjGlanceWords.risk(item.risk, english: g.english), NahjGlanceWords.age(since: item.since, now: now, english: g.english)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2.monospacedDigit()).foregroundStyle(ink.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            Link(destination: NahjLink.url(NahjApprovalLink.destination(item.id))) {
                Text(NahjGlanceWords.say("افتح", "Open", g.english)).font(.caption.weight(.bold)).foregroundStyle(ink.accent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().strokeBorder(ink.accent.opacity(0.6)))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(ink.plain ? 0 : ink.light ? 0.55 : 0.07)))
    }
}

struct NahjWorkFace: View {
    let state: NahjGlanceState
    let now: Date
    var size: NahjFaceSize = .small
    let ink: NahjInk
    var deviceEnglish = false

    var body: some View {
        Group {
            if let g = state.shown, let w = g.work { face(g, w) }
            else { nahjQuiet(state, deviceEnglish: deviceEnglish, ink: ink) }
        }
        .environment(\.layoutDirection, (state.english ?? deviceEnglish) ? .leftToRight : .rightToLeft)
    }

    /// The next case's state and code; only counts when the reading came from the app's own briefing.
    private func next(_ g: NahjGlance, _ w: NahjGlanceWork) -> String {
        if let t = w.next { return NahjGlanceWords.state(t.state, english: g.english) }
        return NahjGlanceWords.open(w.open, english: g.english)
    }

    @ViewBuilder private func face(_ g: NahjGlance, _ w: NahjGlanceWork) -> some View {
        let urgent = w.next?.state == "escalated"
        let head = NahjHead(title: NahjGlanceWords.say("عملي اليوم", "My work", g.english), symbol: "point.topleft.down.to.point.bottomright.curvepath", state: state, now: now, ink: ink, compact: size == .small)
        let route = NahjRoute(count: w.open, urgent: urgent, rightToLeft: !g.english, ink: ink)
            .environment(\.layoutDirection, .leftToRight).opacity(state.old ? 0.45 : 1)
        if size == .small {
            VStack(alignment: .leading, spacing: 3) {
                head
                route.frame(maxHeight: .infinity)
                Text(next(g, w)).font(.subheadline.weight(.bold)).foregroundStyle(urgent ? ink.rose : ink.ink).lineLimit(2).minimumScaleFactor(0.7)
                if let t = w.next {
                    Text(verbatim: t.label.isEmpty ? t.code : t.label).font(.caption).foregroundStyle(ink.muted).lineLimit(1).privacySensitive()
                    Text(NahjGlanceWords.open(w.open, english: g.english)).font(.caption2).foregroundStyle(ink.muted).lineLimit(1)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                head
                Text(next(g, w)).font(.headline).foregroundStyle(urgent ? ink.rose : ink.ink).lineLimit(1).minimumScaleFactor(0.8)
                if let t = w.next {
                    Text(verbatim: [t.label, t.code].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(ink.muted).lineLimit(1).privacySensitive()
                }
                route.frame(maxHeight: .infinity)
                HStack(spacing: 8) {
                    // Without a next case the headline already is the count.
                    if w.next != nil { Text(NahjGlanceWords.open(w.open, english: g.english)).font(.caption.weight(.semibold)).foregroundStyle(ink.ink).lineLimit(1) }
                    Spacer(minLength: 0)
                    Link(destination: NahjLink.url("work")) {
                        Text(NahjGlanceWords.say("العمل", "Work", g.english)).font(.caption.weight(.bold)).foregroundStyle(ink.accent)
                            .padding(.horizontal, 12).padding(.vertical, 4).background(Capsule().strokeBorder(ink.accent.opacity(0.6)))
                    }
                }
            }
        }
    }
}

struct NahjHealthFace: View {
    let state: NahjGlanceState
    let now: Date
    var size: NahjFaceSize = .medium
    let ink: NahjInk
    var deviceEnglish = false

    var body: some View {
        Group {
            if let g = state.shown {
                if let h = g.health { face(g, h) }
                // A widget already on a Home Screen is never blank: before the first server reading it says what the app knows.
                else { NahjWorkFace(state: state, now: now, size: size == .small ? .small : .medium, ink: ink, deviceEnglish: deviceEnglish) }
            } else { nahjQuiet(state, deviceEnglish: deviceEnglish, ink: ink) }
        }
        .environment(\.layoutDirection, (state.english ?? deviceEnglish) ? .leftToRight : .rightToLeft)
    }

    private func count(_ n: Int, _ label: String, _ tint: Color, _ symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption2.weight(.bold)).foregroundStyle(tint)
            Text(verbatim: "\(n)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(ink.ink)
            Text(label).font(.caption).foregroundStyle(ink.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder private func face(_ g: NahjGlance, _ h: NahjGlanceHealth) -> some View {
        let tint = h.paused ? ink.rose : h.stopped > 0 ? ink.brass : ink.ink
        let head = NahjHead(title: NahjGlanceWords.say("الأتمتة", "Automation", g.english), symbol: "shield", state: state, now: now, ink: ink, compact: size == .small)
        let words = Text(NahjGlanceWords.health(h, english: g.english)).font(.headline).foregroundStyle(tint).lineLimit(2).minimumScaleFactor(0.75)
        let ring = NahjGovernanceRing(health: h, ink: ink).opacity(state.old ? 0.45 : 1)
        let counts = VStack(alignment: .leading, spacing: 3) {
            count(h.running, NahjGlanceWords.say("عاملة", "running", g.english), ink.accent, "circle.fill")
            count(h.stopped, NahjGlanceWords.say("موقوفة", "stopped", g.english), ink.brass, "circle.dashed")
        }
        let since = Group {
            if h.paused, let at = h.pausedAt {
                Text(NahjGlanceWords.say("منذ ", "Since ", g.english) + NahjGlanceWords.stamp(Date(timeIntervalSince1970: Double(at)), now: now, english: g.english))
                    .font(.caption.monospacedDigit()).foregroundStyle(ink.rose)
            }
        }
        switch size {
        case .small:
            VStack(spacing: 3) { head; ring.frame(maxHeight: .infinity); words.multilineTextAlignment(.center) }
        case .medium:
            VStack(alignment: .leading, spacing: 4) {
                head
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) { words; since; Spacer(minLength: 0); counts }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ring.frame(width: 88)
                }
            }
        case .large:
            VStack(alignment: .leading, spacing: 10) {
                head
                ring.frame(maxWidth: .infinity, maxHeight: .infinity)
                words
                since
                HStack(spacing: 16) { counts; Spacer(minLength: 0) }
                if let w = g.work, w.escalated > 0 {
                    Label(NahjGlanceWords.say("حالات مُصعَّدة: ", "Escalated cases: ", g.english) + "\(w.escalated)", systemImage: "arrow.up.circle")
                        .font(.caption.weight(.semibold)).foregroundStyle(ink.brass)
                }
                Link(destination: NahjLink.url("control")) {
                    Text(NahjGlanceWords.say("التحكم", "Control", g.english)).font(.caption.weight(.bold)).foregroundStyle(ink.accent)
                        .padding(.horizontal, 14).padding(.vertical, 5).background(Capsule().strokeBorder(ink.accent.opacity(0.6)))
                }
            }
        }
    }
}
