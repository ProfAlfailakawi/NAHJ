import SwiftUI

// MARK: - «شاشة القفل»: the one place for the Lock Screen card
//
// One row per screen opens it: «المزيد» on the phone, the sidebar on iPad and iPhone Duo open. The page is the shared
// `LiveScreenPage`: the card's picture, one main switch, then only what this role can receive. The ordinary notification is the
// server's and stays as it was.
//
// The emergency stop has no card switch of its own and the third-hide question never stops it: it shows while the main switch is
// on, so it is not among the cards, only among the sounds. What is chosen here reaches the server with the next registration.

struct NahjCardsScreen: View {
    var body: some View { NahjCardsPage(english: !NahjNative.shared.arabic) }
}

enum NahjCardWords {
    static func rowTitle(english: Bool) -> String { english ? "Lock Screen" : "شاشة القفل" }
    static func kindDetail(_ m: NahjMoment, english: Bool) -> String {
        switch m {
        case .emergency: return english ? "While the emergency stop is on, and when work resumes." : "ما دام الإيقاف الطارئ فعّالاً، وحين يُستأنف العمل."
        case .approvals: return english ? "Requests waiting for your decision." : "طلبات اعتماد تنتظر قرارك."
        case .escalated: return english ? "Tasks that were escalated to you." : "مهام صُعّدت إليك."
        case .connector: return english ? "A link to another system is failing." : "حين يتعطل الاتصال بأحد الأنظمة."
        case .training: return english ? "Ready, and waiting for your promotion decision." : "اكتملت شروطها وتنتظر قرار ترقيتها."
        case .request: return english ? "Your own request, and the decision on it." : "طلبك أنت، والقرار فيه."
        case .teaching: return english ? "A teaching session being recorded." : "جلسة تعليم تُسجَّل."
        }
    }
    static func summary(deciders: Bool, english: Bool) -> String {
        if deciders {
            return english ? "What waits for your decision appears, and goes once handled. An emergency stop always shows."
                : "يظهر ما ينتظر قرارك ويختفي حين تحسمه، ومعه الإيقاف الطارئ إن وقع."
        }
        return english ? "Your own request or teaching session appears, then goes when it is over."
            : "يظهر طلبك أو جلسة تعليمك، ثم يختفي حين تنتهي."
    }
    static func privacy(english: Bool) -> String { english ? "No names, amounts or addresses on the card." : "لا أسماء ولا مبالغ ولا عناوين على البطاقة." }
}

private struct NahjCardsPage: View {
    @StateObject private var model: LiveControlCenterModel
    @State private var cardUp = false
    @Environment(\.scenePhase) private var phase
    private let english: Bool
    private let deciders: Bool

    init(english: Bool) {
        self.english = english
        let role = NahjNative.shared.role
        deciders = NahjLiveCalm.decides(role: role)
        func row(_ m: NahjMoment, hasCard: Bool = true) -> LiveControlKind {
            LiveControlKind(kind: m.metricKind, title: NahjLiveFace.Words.title(m, arabic: !english), detail: NahjCardWords.kindDetail(m, english: english),
                            symbol: NahjLiveFace.Words.symbol(m), hasAlert: m.decisive, hasCard: hasCard)
        }
        // The emergency stop has no card switch, but its sound can be muted and unmuted.
        let kinds = (deciders ? [row(.emergency, hasCard: false)] : []) + NahjLiveCalm.pageKinds(role: role).map { row($0) }
        _model = StateObject(wrappedValue: LiveControlCenterModel(
            kinds: kinds, settings: NahjLive.screenSettings, english: english,
            onChange: { edited in MainActor.assumeIsolated { NahjLive.applyScreen(edited) } }))
    }

    var body: some View {
        LiveScreenPage(tint: NahjPalette.accent, summary: NahjCardWords.summary(deciders: deciders, english: english),
                       privacy: NahjCardWords.privacy(english: english), model: model,
                       hideToday: cardUp ? { Task { @MainActor in await NahjLive.hide() } } : nil) { preview }
            .onAppear {
                model.settings = NahjLive.screenSettings
                cardUp = NahjLive.running
            }
            // The last kind switched off is the main switch off: the page says so.
            .onChange(of: model.settings) { settings in
                let stored = NahjLive.screenSettings
                if settings != stored { model.settings = stored }
                // A card that was just switched off takes a moment to leave.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    cardUp = NahjLive.running
                }
            }
            .onChange(of: phase) { _ in cardUp = NahjLive.running }
    }

    /// The card itself (the widget draws this same view), with a made-up count.
    private var preview: some View {
        let now = Date()
        var state = NahjLiveState(pending: 3, since: now.addingTimeInterval(-45 * 60), risk: 2, arabic: !english)
        if !deciders {
            state.moment = NahjMoment.request.rawValue
            state.n = 1
            state.pending = 0
        }
        return NahjLiveFaceView(face: NahjLiveFace.make(state: state, now: now), surface: .lockScreen, now: now)
            .background(NahjPalette.field, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
