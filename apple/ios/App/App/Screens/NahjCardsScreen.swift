import SwiftUI

// MARK: - «بطاقات شاشة القفل»: which card, which sound, quiet hours (the calm charter's one settings page)
//
// Mounted once, as one row in «المزيد» (the list that already holds the appearance and the account); it adds no search, help or bell,
// so it repeats no control the screen or the Duo rail has. The kit's model and strings drive it, but the page is NAHJ's own: the
// kit's page also draws «إشعار عادي عند تعطيل البطاقة», a choice NAHJ does not have (the ordinary notification is the server's and
// stays as it was), so that section is not drawn. The kit is not edited.
//
// The emergency stop has no card switch: it can only be muted, so a card about a stop that is on can never be silently and
// permanently switched off. Every other kind can be turned off here and turned back on here, which is also the way back after
// answering «إيقاف» to the third-hide question. What is chosen here reaches the server with the next registration.

struct NahjCardsScreen: View {
    var body: some View { NahjCardsPage(english: !NahjNative.shared.arabic) }
}

enum NahjCardWords {
    static func rowTitle(english: Bool) -> String { english ? "Lock Screen cards" : "بطاقات شاشة القفل" }
    static func kindDetail(_ m: NahjMoment, english: Bool) -> String {
        switch m {
        case .emergency: return english ? "While the emergency stop is on, and when work resumes." : "ما دام الإيقاف الطارئ فعّالاً، وحين يُستأنف العمل."
        case .approvals: return english ? "Requests waiting for your decision." : "طلبات اعتماد تنتظر قرارك."
        case .escalated: return english ? "Tasks that were escalated to you." : "مهام صُعّدت إليك."
        case .connector: return english ? "A connector that is in trouble." : "موصل متعثر."
        case .training: return english ? "Skills ready to be promoted." : "مهارات جاهزة للترقية."
        case .request: return english ? "Your own request, and the decision on it." : "طلبك أنت، والقرار فيه."
        case .teaching: return english ? "A teaching session being recorded." : "جلسة تعليم تُسجَّل."
        }
    }
    static func soundHeader(english: Bool) -> String { english ? "Sound" : "الصوت" }
    static func alertsFooter(english: Bool) -> String {
        english ? "One sound, only when something new needs a decision. Everything else updates silently." : "صوت واحد، حين يستجد ما يحتاج قراراً. غير ذلك يتحدّث بصمت."
    }
    static func quietFooter(english: Bool) -> String { english ? "In these hours a card updates silently." : "في هذه الساعات تتحدّث البطاقة بصمت." }
}

private struct NahjCardsPage: View {
    @StateObject private var model: LiveControlCenterModel
    private let english: Bool

    init(english: Bool) {
        self.english = english
        var strings: LiveControlStrings = english ? .english : .arabic
        strings.title = NahjCardWords.rowTitle(english: english)
        strings.alertsHeader = NahjCardWords.soundHeader(english: english)
        strings.alertsFooter = NahjCardWords.alertsFooter(english: english)
        strings.quietFooter = NahjCardWords.quietFooter(english: english)
        let kinds = NahjMoment.allCases.map {
            LiveControlKind(kind: $0.metricKind, title: NahjLiveFace.Words.title($0, arabic: !english), detail: NahjCardWords.kindDetail($0, english: english),
                            symbol: NahjLiveFace.Words.symbol($0), hasAlert: $0.decisive)
        }
        _model = StateObject(wrappedValue: LiveControlCenterModel(
            kinds: kinds, settings: NahjLive.calmSettings, english: english, strings: strings,
            onChange: { edited in
                Task { @MainActor in
                    // A kind turned back on also loses an old «stopped» mark, so nothing stays off behind the person's back.
                    var h = NahjLive.hideMemory
                    for m in NahjMoment.allCases where m.offable && edited.cardAllowed(kind: m.metricKind) { h.resume(kind: m.metricKind) }
                    NahjLive.hideMemory = h
                    NahjLive.calmSettings = edited
                    NahjLive.settingsChanged()
                }
            }))
    }

    var body: some View {
        let strings = model.strings
        Form {
            Section {
                // The emergency stop has no switch here: it can only be muted below.
                ForEach(model.kinds.filter { k in NahjMoment.allCases.first { $0.metricKind == k.kind }?.offable == true }) { kind in
                    Toggle(isOn: model.cardBinding(kind.kind)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label { Text(verbatim: kind.title) } icon: { Image(systemName: kind.symbol ?? "rectangle") }
                            if let detail = kind.detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                }
            } header: { Text(verbatim: strings.cardsHeader) } footer: { Text(verbatim: strings.cardsFooter) }

            Section {
                ForEach(model.kinds.filter(\.hasAlert)) { kind in
                    Toggle(isOn: model.alertBinding(kind.kind)) { Label { Text(verbatim: kind.title) } icon: { Image(systemName: kind.symbol ?? "bell") } }
                }
            } header: { Text(verbatim: strings.alertsHeader) } footer: { Text(verbatim: strings.alertsFooter) }

            Section {
                Toggle(isOn: model.quietEnabled) { Text(verbatim: strings.quietToggle) }
                if model.settings.quiet.enabled {
                    DatePicker(selection: model.quietStart, displayedComponents: .hourAndMinute) { Text(verbatim: strings.quietFrom) }
                    DatePicker(selection: model.quietEnd, displayedComponents: .hourAndMinute) { Text(verbatim: strings.quietTo) }
                }
            } header: { Text(verbatim: strings.quietHeader) } footer: { Text(verbatim: strings.quietFooter) }
        }
        .navigationTitle(Text(verbatim: strings.title))
        .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
        .environment(\.locale, Locale(identifier: english ? "en_US" : "ar_KW@numbers=latn"))
    }
}
