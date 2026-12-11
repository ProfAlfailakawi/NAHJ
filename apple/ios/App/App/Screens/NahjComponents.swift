import SwiftUI

// MARK: - Which web destination each native screen replaces

enum NahjScreen: String, CaseIterable {
    case today, learn, work
    /// The sections of NahjMoreScreens.swift. «المهارات» is not one of them: its promotion review, kill switch, rollback and
    /// signed manual live on the page, so that tab shows the page itself (its icon and place in the tab bar are unchanged).
    case practice, control, audit, analytics, connections, people, sectors
    /// The id the page publishes for it in `window.__nativeNav` (also the id of its tab).
    var root: String { rawValue }

    /// Web-first (owner, Dec 9 2026: «الويب جميل … التطبيقات تلوث بصري»): every destination shows the page itself inside the
    /// native chrome (tab bar, Duo rail, widgets, Siri, Live Activities). The native screens stay compiled as a fallback design;
    /// put a case back here to route it natively again, only once it is shown side by side to be more beautiful than its page.
    static let routedNatively: Set<NahjScreen> = []

    /// The native screen for a destination id, or nil when the page itself shows it.
    static func routed(_ id: String?) -> NahjScreen? {
        guard let id, let screen = NahjScreen(rawValue: id), routedNatively.contains(screen) else { return nil }
        return screen
    }
}

// MARK: - A native screen laid over the web view that stays underneath it

/// What a native screen may ask of the shell.
@MainActor
final class NahjHostActions: ObservableObject {
    // Set by the host that draws the screen (NahjHost here; MacHost in the Mac target).
    var openApprovalSheet: (String) -> Void = { _ in }
    var openPage: () -> Void = {}
    var goTo: (String) -> Void = { _ in }
    /// Present an approval request (the decision sheet), exactly as the page's own dialog does.
    func openApproval(_ id: String) { openApprovalSheet(id) }
    /// Bring the page forward on this very section («افتح في الويب»).
    func showPage() { openPage() }
    /// Go to another destination of the dock (a tab, or «المزيد» for the rest).
    func go(_ id: String) { goTo(id) }
}

#if canImport(UIKit)
/// The web view is never taken out of the window (sign-in, the live atlas, print, downloads and every web
/// destination live in it). The native screen is drawn above the very slot the page would have filled; an explicit
/// «افتح في الويب» lifts the native layer, and the page's own sections stay exactly as they were.
struct NahjHost<Content: View>: View {
    @ObservedObject var model: ShellModel
    let screen: NahjScreen
    let placement: ShellPlacement
    var stopsAtBottomBar = false
    var ignoredEdges: Edge.Set = [.top, .bottom]
    @ViewBuilder var native: () -> Content

    @ObservedObject private var data = NahjNative.shared
    @StateObject private var actions = NahjHostActions()
    @State private var forcedWeb = false
    @State private var sheetApproval: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// This destination is the one the person is on (all tabs exist at once in a tab bar; only this one answers the page).
    private var isActive: Bool { model.active == screen.root }
    private var showWeb: Bool { forcedWeb }

    var body: some View {
        ZStack {
            WebSlot(placement: placement, stopsAtBottomBar: stopsAtBottomBar)
                .ignoresSafeArea(edges: ignoredEdges)
                .accessibilityHidden(!showWeb)
                .allowsHitTesting(showWeb)
            if !showWeb {
                native()
                    .environmentObject(actions)
                    .environment(\.layoutDirection, data.arabic ? .rightToLeft : .leftToRight)
                    .environment(\.locale, KitConfig.locale(english: !data.arabic))
                    .background(KitTheme.background.ignoresSafeArea())
                    .kitPageEnter()
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if showWeb {
                Button { backToNative() } label: {
                    Label(data.arabic ? "الشاشة الأصلية" : "Native screen", systemImage: "rectangle.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                }
                .buttonStyle(KitPress())
                .foregroundStyle(KitTheme.accent)
                .padding(14)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .onAppear {
            actions.openPage = {
                withAnimation(KitMotion.animation(KitMotion.quick, reduce: reduceMotion)) { forcedWeb = true }
            }
            actions.openApprovalSheet = { id in
                KitHaptics.select()
                sheetApproval = id
            }
            actions.goTo = { id in
                KitHaptics.select()
                model.open(id)
            }
            takePageApproval()
        }
        // The person moved to another destination: coming back finds the native screen again.
        .onChange(of: model.active) { _ in
            if forcedWeb, !isActive { backToNativeState(notify: false) }
            takePageApproval()
        }
        // The page opened an approval by itself (a push tap, the bell, the command palette): shown natively, closed there.
        .onChange(of: data.pageApproval) { _ in takePageApproval() }
        .onChange(of: data.deepApproval) { _ in takePageApproval() }
        .onChange(of: forcedWeb) { forced in
            if forced { data.webForced.insert(screen.root) } else { data.webForced.remove(screen.root) }
            takePageApproval()
        }
        // The page stands in for the native screen: the split view's own bar is hidden there, as for any web destination.
        .modifier(HideSplitBar(hidden: placement == .split && forcedWeb))
        .sheet(item: Binding(get: { sheetApproval.map(NahjSheetID.init) }, set: { sheetApproval = $0?.id })) { item in
            NahjApprovalSheet(approvalID: item.id)
                .environment(\.layoutDirection, data.arabic ? .rightToLeft : .leftToRight)
                .environment(\.locale, KitConfig.locale(english: !data.arabic))
        }
    }

    private func takePageApproval() {
        let deep = data.deepApproval
        guard isActive, !showWeb, let id = deep ?? data.pageApproval, sheetApproval != id else { return }
        sheetApproval = id
        if deep != nil { NahjNative.shared.consumeDeepApproval() } else { NahjNative.shared.closePageApproval() }
    }

    private func backToNative() {
        KitHaptics.select()
        backToNativeState(notify: true)
    }

    private func backToNativeState(notify: Bool) {
        withAnimation(KitMotion.animation(KitMotion.quick, reduce: reduceMotion)) { forcedWeb = false }
        if notify { NotificationCenter.default.post(name: .nahjReturnedFromPage, object: nil) }
    }
}

#endif

struct NahjSheetID: Identifiable { let id: String }

#if canImport(UIKit)
private struct HideSplitBar: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        if hidden { content.toolbar(.hidden, for: .navigationBar) } else { content }
    }
}

/// What a destination shows: the native screen when it has one, else the page as before.
struct NahjContent: View {
    @ObservedObject var model: ShellModel
    let id: String
    let placement: ShellPlacement
    var stopsAtBottomBar = false
    var ignoredEdges: Edge.Set = [.top, .bottom]

    var body: some View {
        if let screen = NahjScreen.routed(id) {
            NahjHost(model: model, screen: screen, placement: placement, stopsAtBottomBar: stopsAtBottomBar, ignoredEdges: ignoredEdges) {
                NahjScreens.view(screen)
            }
        } else {
            WebSlot(placement: placement, stopsAtBottomBar: stopsAtBottomBar)
                .ignoresSafeArea(edges: ignoredEdges)
                .duoTabLoading()
                // A destination that stays web has no navigation bar of its own in the split view (the sidebar button is the shell's).
                .modifier(HideSplitBar(hidden: placement == .split))
                // A web-first tab root keeps the Duo-closed rail's top capsule (search, ؟), and only there.
                .modifier(WebTabRail(active: placement == .tabs, drawn: { ShellRailButtons.draws(in: $0) }) { ShellRailButtons() })
                // A web page opened from «المزيد» carries search, ؟ and the bell, as الجدول's do (its tab roots stay bare, as there).
                .toolbar {
                    if placement == .stack {
                        ToolbarItemGroup(placement: .primaryAction) { ShellRailButtons() }
                    }
                }
        }
    }
}

#endif

@MainActor
enum NahjScreens {
    @ViewBuilder
    static func view(_ screen: NahjScreen) -> some View {
        switch screen {
        case .today: NahjTodayScreen()
        case .learn: NahjLearnScreen()
        case .work: NahjWorkScreen()
        case .practice: NahjPracticeScreen()
        case .control: NahjControlScreen()
        case .audit: NahjAuditScreen()
        case .analytics: NahjAnalyticsScreen()
        case .connections: NahjConnectionsScreen()
        case .people: NahjPeopleScreen()
        case .sectors: NahjSectorsScreen()
        }
    }
}

// MARK: - Navigation: own stack, or the parent's («المزيد» already pushes the screen inside its own stack)

private struct NahjEmbeddedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var nahjEmbedded: Bool {
        get { self[NahjEmbeddedKey.self] }
        set { self[NahjEmbeddedKey.self] = newValue }
    }
}

struct NahjStack<Content: View>: View {
    @Environment(\.nahjEmbedded) private var embedded
    @ViewBuilder var content: () -> Content
    var body: some View {
        if embedded { content() } else { NavigationStack { content() } }
    }
}

/// A pushed case (its own type, so it never collides with the shell's own destinations).
struct NahjWorkRoute: Hashable { let id: String }

// MARK: - Small building blocks

/// The reading width on a wide screen (iPad, Mac, Duo open): content never stretches edge to edge.
struct NahjReadable: ViewModifier {
    var maxWidth: CGFloat = 820
    func body(content: Content) -> some View {
        content.frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
    }
}
extension View { func nahjReadable(_ width: CGFloat = 820) -> some View { modifier(NahjReadable(maxWidth: width)) } }

/// A native screen's menu: refresh (⌘R on a keyboard) and «open on the web».
struct NahjMenu: ToolbarContent {
    var arabic: Bool
    var refresh: (() -> Void)?
    var openWeb: (() -> Void)?
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if refresh != nil || openWeb != nil {
                Menu {
                    if let refresh {
                        Button { refresh() } label: { Label(arabic ? "تحديث" : "Refresh", systemImage: "arrow.clockwise") }
                            .keyboardShortcut("r", modifiers: .command)
                    }
                    if let openWeb { Button { openWeb() } label: { Label(arabic ? "افتح هذه الشاشة في الويب" : "Open this screen on the web", systemImage: "safari") } }
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(arabic ? "المزيد من الخيارات" : "More options")
            }
#if canImport(UIKit) // Duo rail: one capsule as in الجدول — ⋯, search, ؟, bell (the shell is iPhone/iPad only)
            ShellRailButtons()
#endif
        }
    }
}

/// A failed action, inline; the screen stays as it was.
struct NahjBanner: View {
    let message: String
    var tone: Color = KitTheme.danger
    var symbol = "exclamationmark.circle.fill"
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
            Text(message).font(.footnote).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(tone)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.opacity(0.1), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The page's primary button: the brand's deep green with white text.
struct NahjPrimaryButton: View {
    let title: String
    var symbol: String?
    var busy = false
    var disabled = false
    var tone: Color = KitTheme.brand
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                else if let symbol { Image(systemName: symbol) }
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 16)
            .background(tone.opacity(disabled ? 0.4 : 1), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
        }
        .buttonStyle(KitPress())
        .disabled(disabled || busy)
    }
}

/// The secondary button: outlined.
struct NahjSecondaryButton: View {
    let title: String
    var symbol: String?
    var busy = false
    var disabled = false
    var tone: Color = KitTheme.accent
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView() } else if let symbol { Image(systemName: symbol) }
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(tone)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 16)
            .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous).strokeBorder(tone.opacity(disabled ? 0.3 : 0.6), lineWidth: 1))
        }
        .buttonStyle(KitPress())
        .disabled(disabled || busy)
    }
}

/// A visitor on a screen that needs an account.
struct NahjSignedOut: View {
    let arabic: Bool
    var body: some View {
        KitEmptyView(symbol: "person.crop.circle.badge.questionmark",
                     title: arabic ? "ادخل لترى عملك" : "Sign in to see your work",
                     message: arabic ? "تظهر هنا بيانات مؤسستك بعد الدخول." : "Your organisation's data appears here once you sign in.")
    }
}

extension NLabels {
    @MainActor static func riskTint(_ risk: String) -> Color {
        switch risk {
        case "critical": return KitTheme.danger
        case "high": return KitTheme.danger
        case "medium": return KitTheme.warning
        default: return KitTheme.success
        }
    }
}

/// A section's heading with its count, the page's `SectionTitle`.
struct NahjSectionTitle: View {
    let title: String
    var meta: String?
    var symbol: String?
    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).foregroundStyle(KitTheme.accent).accessibilityHidden(true) }
            Text(title).font(KitTheme.headline())
            Spacer(minLength: 8)
            if let meta { Text(meta).font(.subheadline.monospacedDigit()).foregroundStyle(KitTheme.textSecondary) }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// One number with its words: a tile of the pulse. The number rolls to its new value (still, under Reduce Motion).
struct NahjStat: View {
    let value: String
    let label: String
    var symbol: String
    var tint: Color = KitTheme.accent
    /// Recent values drawn as a small line beside the number (the page's DnaSpark on «نشاط اليوم»).
    var spark: [Double]? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(tint.opacity(0.14)))
                    .accessibilityHidden(true)
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let spark, spark.count > 1 {
                    Spacer(minLength: 4)
                    NahjSpark(values: spark, tint: tint).frame(width: 64, height: 24)
                }
            }
            Text(value).font(KitTheme.number(.title)).foregroundStyle(KitTheme.textPrimary)
                // At accessibility sizes the number is never squeezed or cut: it wraps and the tile grows.
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.6).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .contentTransition(.numericText())
                .animation(KitMotion.animation(KitMotion.spring, reduce: reduceMotion), value: value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard(padding: KitTheme.Space.m)
        .accessibilityElement(children: .combine)
    }
}

/// The case's stages, drawn from its `state` alone. Under Reduce Motion nothing moves.
struct NahjStepper: View {
    let steps: [NStep]
    var compact = false
    private func tint(_ s: NStep.State) -> Color {
        switch s {
        case .done: return KitTheme.success
        case .current: return KitTheme.accent
        case .returned: return KitTheme.warning
        case .blocked: return KitTheme.warning
        case .pending: return KitTheme.separator
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 3) {
                ForEach(steps) { s in
                    Capsule().fill(tint(s.state)).frame(height: compact ? 4 : 6)
                }
            }
            .accessibilityHidden(true)
            if !compact {
                // Only what a person needs: where the case is now, and the stages in words for a screen reader.
                if let now = steps.first(where: { $0.state == .current || $0.state == .blocked || $0.state == .returned }) {
                    Text(now.label).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(steps.map { "\($0.label): \(Self.word($0.state))" }.joined(separator: "، "))
    }
    private static func word(_ s: NStep.State) -> String {
        let ar = NahjNative.shared.arabic
        switch s {
        case .done: return ar ? "تمّت" : "done"
        case .current: return ar ? "الآن" : "current"
        case .pending: return ar ? "لاحقاً" : "upcoming"
        case .returned: return ar ? "رُفعت" : "returned"
        case .blocked: return ar ? "موقوفة" : "paused"
        }
    }
}

// MARK: - Drawn figures (the page's DnaRing / DnaSpark), still under Reduce Motion

/// A ring that draws itself to its share once, with its number in the middle. `value == nil` shows «—» on an empty track.
struct NahjRing: View {
    let value: Double?
    var max: Double = 100
    var size: CGFloat = 140
    var stroke: CGFloat = 12
    var label: String?
    var sublabel: String?
    var tint: Color = KitTheme.accent
    var accessibilityText: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    private var fraction: CGFloat {
        guard let value, max > 0, value.isFinite else { return 0 }
        return CGFloat(Swift.min(1, Swift.max(0, value / max)))
    }

    var body: some View {
        ZStack {
            Circle().stroke(KitTheme.separator.opacity(0.6), lineWidth: stroke)
            Circle().trim(from: 0, to: drawn || reduceMotion ? fraction : 0)
                .stroke(AngularGradient(colors: [tint.opacity(0.75), tint], center: .center), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(label ?? (value.map { NNumbers.plain(($0 * 10).rounded() / 10) + "%" } ?? "—"))
                    .font(KitTheme.number(size >= 120 ? .title : .footnote)).foregroundStyle(KitTheme.textPrimary)
                    .minimumScaleFactor(0.6).lineLimit(1)
                if let sublabel, size >= 100 {
                    Text(sublabel).font(.caption2).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).lineLimit(2)
                }
            }
            .padding(stroke + 6)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !drawn else { return }
            withAnimation(KitMotion.animation(.easeOut(duration: 0.9), reduce: reduceMotion)) { drawn = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText ?? [label ?? value.map { NNumbers.plain($0) } ?? "—", sublabel ?? ""].filter { !$0.isEmpty }.joined(separator: " "))
    }
}

/// A small line of recent values (the page's DnaSpark), drawn once.
struct NahjSpark: View {
    let values: [Double]
    var tint: Color = KitTheme.success
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    var body: some View {
        GeometryReader { g in
            let top = Swift.max(values.max() ?? 1, 1)
            Path { p in
                guard values.count > 1 else { return }
                for (i, v) in values.enumerated() {
                    let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(values.count - 1),
                                     y: g.size.height - 2 - (g.size.height - 4) * CGFloat(v / top))
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
            }
            .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .onAppear {
            guard !drawn else { return }
            withAnimation(KitMotion.animation(.easeOut(duration: 0.8), reduce: reduceMotion)) { drawn = true }
        }
        .accessibilityHidden(true)
    }
}

/// A measured number with its basis behind an ⓘ (the page's `Metric` / `Guard`): «94%» of what, on how many cases.
struct NahjMeasureTile: View {
    let symbol: String
    let value: String
    let label: String
    var basis: String?
    var sample: Int?
    var tint: Color = KitTheme.accent
    var alarming = false
    @ObservedObject private var native = NahjNative.shared
    @State private var open = false
    private var ar: Bool { native.arabic }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.footnote.weight(.bold)).foregroundStyle(alarming ? KitTheme.danger : tint)
                    .frame(width: 26, height: 26).background(Circle().fill((alarming ? KitTheme.danger : tint).opacity(0.14)))
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                if let basis, !basis.isEmpty {
                    Button { KitHaptics.select(); withAnimation(KitMotion.quick) { open.toggle() } } label: {
                        Image(systemName: open ? "info.circle.fill" : "info.circle").foregroundStyle(KitTheme.textSecondary)
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ar ? "أساس القياس" : "Measurement basis")
                }
            }
            Text(value).font(KitTheme.number(.title2)).foregroundStyle(value == "—" ? KitTheme.textSecondary : (alarming ? KitTheme.danger : KitTheme.textPrimary))
                .minimumScaleFactor(0.7).lineLimit(1)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            if open, let basis {
                VStack(alignment: .leading, spacing: 4) {
                    Text(NWords.measureBasis(basis, arabic: ar)).font(.footnote).foregroundStyle(KitTheme.textPrimary).fixedSize(horizontal: false, vertical: true)
                    if let sample { Text((ar ? "حجم العيّنة: " : "Sample: ") + "\(sample)").font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary) }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s, style: .continuous))
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard(padding: KitTheme.Space.m)
        .accessibilityElement(children: .contain)
    }
}
