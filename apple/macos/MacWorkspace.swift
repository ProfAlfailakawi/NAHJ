import AppKit
import SwiftUI

// MARK: - The window: نهج's sections in a sidebar, each one native where a native screen exists
//
// One window, one web view. The sidebar lists exactly what the page publishes for the signed-in account; a section
// with a native screen (اليوم، التعلّم، العمل and the read-mostly ones) is drawn natively over the page, with real
// data fetched through the page's own session; every other section is the page itself, in the same pane.

/// Window-level state the menu bar and the views share.
@MainActor
final class MacChrome: ObservableObject {
    static let shared = MacChrome()
    @Published var finding = false
    @Published var columns: NavigationSplitViewVisibility = .all
}

struct MacRoot: View {
    @ObservedObject private var model = ShellModel.shared
    @ObservedObject private var web = ShellModel.shared.bridge
    @ObservedObject private var chrome = MacChrome.shared
    @State private var veil = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView(columnVisibility: $chrome.columns) {
            MacSidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 256, max: 320)
        } detail: {
            MacDetail()
        }
        .navigationSplitViewStyle(.balanced)
        .overlay {
            if veil {
                MacLaunchVeil()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.03)))
            }
        }
        .overlay(alignment: .bottom) { MacNoticeBar(host: web) }
        .tint(KitTheme.accent)
        .environment(\.layoutDirection, model.english ? .leftToRight : .rightToLeft)
        .environment(\.locale, KitConfig.locale(english: model.english))
        .onAppear {
            MacTheme.apply(model.themeChoice)
            lift(after: 12)   // never hold the window hostage
        }
        .onReceive(model.$pageReady) { ready in if ready { lift(after: 0.25) } }
    }

    private func lift(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard veil else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.55)) { veil = false }
        }
    }
}

// MARK: - Launch

/// The window's first moments: the app's background and its own icon, breathing until the page has drawn.
struct MacLaunchVeil: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false
    var body: some View {
        ZStack {
            KitBackdrop()
            VStack(spacing: 18) {
                ZStack {
                    Circle().strokeBorder(KitTheme.accent.opacity(0.22), lineWidth: 1)
                        .frame(width: 148, height: 148)
                        .scaleEffect(breathe ? 1.12 : 0.94)
                        .opacity(breathe ? 0 : 1)
                    Circle().fill(KitTheme.accent.opacity(0.08)).frame(width: 124, height: 124)
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().interpolation(.high).scaledToFit()
                        .frame(width: 92, height: 92)
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
                }
                Text(ShellBrand.name)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(KitTheme.textPrimary)
                ProgressView().controlSize(.small).tint(KitTheme.accent)
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ShellLang.t("نهج — جارٍ التحميل", "NAHJ — loading"))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { breathe = true }
        }
    }
}

// MARK: - Sidebar

struct MacSidebar: View {
    @ObservedObject private var model = ShellModel.shared
    @ObservedObject private var native = NahjNative.shared
    @ObservedObject private var web = ShellModel.shared.bridge
    @Environment(\.colorScheme) private var scheme

    private var ar: Bool { !model.english }

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.signedIn { sections } else { signedOut }
            footer
        }
        .background(backdrop.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.3), value: model.signedIn)
    }

    /// The app's own paper and a wash of its green from the top corner: the page's backdrop, continued.
    private var backdrop: some View {
        ZStack(alignment: .top) {
            KitTheme.surfaceRaised.opacity(scheme == .dark ? 0.55 : 0.6)
            LinearGradient(colors: [KitTheme.accent.opacity(scheme == .dark ? 0.20 : 0.13), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 220)
        }
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: 42, height: 42)
                .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ShellBrand.name).font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(KitTheme.textPrimary)
                MacPulseLine(state: web.failure != nil ? .down : (model.signedIn ? .live : .idle), arabic: ar,
                             role: native.role.map { NLabels.role($0, arabic: ar) })
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
    }

    private var sections: some View {
        let ids = model.destinations.map(\.id)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(Array(model.grouped(model.destinations).enumerated()), id: \.offset) { _, group in
                    if !group.title.isEmpty {
                        Text(group.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(KitTheme.textSecondary.opacity(0.85))
                            .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(group.items) { item in
                        MacSidebarRow(item: item, selected: model.active == item.id,
                                      number: ids.firstIndex(of: item.id).map { $0 + 1 },
                                      native: NahjScreen(rawValue: item.id) != nil) {
                            if model.active != item.id { model.openDestination(item.id) }
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 10)
        }
    }

    private var signedOut: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 30, weight: .light)).foregroundStyle(KitTheme.accent)
            Text(ar ? "ادخل لتظهر أقسامك" : "Sign in to see your sections")
                .font(.system(.headline, design: .rounded)).multilineTextAlignment(.center)
            Text(ar ? "بعد الدخول من الصفحة تُعرض هنا أقسام مؤسستك بحسب دورك." : "After you sign in on the page, your organisation's sections appear here by role.")
                .font(.callout).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        VStack(spacing: 2) {
            Divider().opacity(0.6).padding(.bottom, 6)
            if model.signedIn {
                MacSidebarRow(item: ShellNavItem(id: ShellScript.accountID, label: ShellLang.t("الحساب والإعدادات", "Account & settings"), badge: 0,
                                                 symbol: "person.crop.circle"),
                              selected: false, number: nil, native: false, neutral: true) {
                    model.openDestination(ShellScript.accountID)
                }
            }
            MacThemeSwitch()
                .padding(.horizontal, 8).padding(.top, 6)
        }
        .padding(.horizontal, 8).padding(.bottom, 10)
    }
}

/// «متصل» with a dot that beats once, the role beside it. Still under Reduce Motion.
struct MacPulseLine: View {
    enum Mode { case live, idle, down }
    let state: Mode
    let arabic: Bool
    var role: String?
    @State private var beat = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { state == .live ? KitTheme.success : state == .down ? KitTheme.warning : KitTheme.textSecondary }
    private var words: String {
        switch state {
        case .live: return role ?? (arabic ? "متصل" : "Connected")
        case .idle: return arabic ? "لم تدخل بعد" : "Not signed in"
        case .down: return arabic ? "تعذّر الاتصال" : "Can't connect"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if state == .live && !reduceMotion {
                    Circle().stroke(tint.opacity(0.5), lineWidth: 1)
                        .frame(width: 7, height: 7)
                        .scaleEffect(beat ? 2.4 : 1).opacity(beat ? 0 : 0.9)
                }
                Circle().fill(tint).frame(width: 7, height: 7)
            }
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
            Text(words).font(.system(size: 11, weight: .medium)).foregroundStyle(KitTheme.textSecondary).lineLimit(1)
        }
        .onAppear {
            guard !reduceMotion else { return }
            // One beat when the state appears, never a loop (DESIGN.md: no continuous motion on decision pages).
            withAnimation(.easeOut(duration: 1.6)) { beat = true }
        }
    }
}

struct MacSidebarRow: View {
    let item: ShellNavItem
    let selected: Bool
    /// ⌘1…⌘9, shown while the pointer is over the row.
    let number: Int?
    /// The section has a native screen.
    let native: Bool
    var neutral = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: item.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Color.white : (neutral ? KitTheme.textSecondary : KitTheme.accent))
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(selected ? AnyShapeStyle(KitTheme.brand.gradient) : AnyShapeStyle((neutral ? KitTheme.textSecondary : KitTheme.accent).opacity(0.13)))
                    )
                    .accessibilityHidden(true)
                Text(item.label)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(KitTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if item.badge > 0 {
                    Text(item.badge > 99 ? "99+" : "\(item.badge)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                        .foregroundStyle(.white)
                        .background(Capsule().fill(KitTheme.brand))
                        .accessibilityLabel(ShellLang.t("\(item.badge) جديدة", "\(item.badge) new"))
                } else if hover, let number, number <= 9 {
                    Text("⌘\(number)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(KitTheme.textSecondary.opacity(0.8))
                        .environment(\.layoutDirection, .leftToRight)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? KitTheme.accent.opacity(0.15) : (hover ? KitTheme.textPrimary.opacity(0.06) : .clear))
            )
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(KitTheme.accent).frame(width: 3, height: 16).offset(x: -1)
                        .transition(.opacity.combined(with: .scale(scale: 0.4)))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { hover = inside }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: selected)
        .help(native ? ShellLang.t("\(item.label) — شاشة أصلية", "\(item.label) — native screen") : item.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// تلقائي / نهاري / ليلي at the foot of the sidebar (the same choice as Settings and the page's account menu).
struct MacThemeSwitch: View {
    @ObservedObject private var model = ShellModel.shared
    var body: some View {
        Picker(ShellLang.t("المظهر", "Appearance"), selection: Binding(get: { model.themeChoice }, set: { model.setTheme($0) })) {
            Label(ShellLang.t("تلقائي", "Auto"), systemImage: "circle.lefthalf.filled").tag("auto")
            Label(ShellLang.t("نهاري", "Light"), systemImage: "sun.max").tag("light")
            Label(ShellLang.t("ليلي", "Dark"), systemImage: "moon").tag("dark")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .labelStyle(.titleOnly)
        .controlSize(.small)
        .help(ShellLang.t("المظهر: تلقائي يتبع الجهاز", "Appearance: Auto follows this Mac"))
    }
}

// MARK: - Detail

struct MacDetail: View {
    @ObservedObject private var model = ShellModel.shared
    @ObservedObject private var web = ShellModel.shared.bridge
    @ObservedObject private var native = NahjNative.shared
    @ObservedObject private var chrome = MacChrome.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var id: String { model.active ?? "" }
    private var screen: NahjScreen? { model.signedIn ? NahjScreen(rawValue: id) : nil }
    private var showNative: Bool { screen != nil && !native.webForced.contains(id) && !chrome.finding }
    private var ar: Bool { !model.english }

    var body: some View {
        ZStack {
            KitTheme.background.ignoresSafeArea()
            MacWebView(host: web)
                .opacity(showNative ? 0 : 1)
                .allowsHitTesting(!showNative)
                .accessibilityHidden(showNative)
            if let screen, showNative {
                MacHost(screen: screen) { NahjScreens.view(screen) }
                    .id(screen)
                    .transition(.opacity)
            }
            if let failure = web.failure, !showNative {
                MacFailure(message: failure, arabic: ar) { web.retry() }
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: showNative)
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                if web.loading && !showNative && web.failure == nil {
                    ProgressView(value: max(0.06, web.progress)).progressViewStyle(.linear).tint(KitTheme.accent)
                        .controlSize(.small).frame(height: 2).transition(.opacity)
                        .accessibilityLabel(ShellLang.t("جارٍ التحميل", "Loading"))
                }
                if chrome.finding { MacFindBar(host: web) { chrome.finding = false }.transition(.move(edge: .top).combined(with: .opacity)) }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: chrome.finding)
        }
        .overlay(alignment: .bottomLeading) {
            if let screen, native.webForced.contains(screen.root), !chrome.finding {
                Button { backToNative(screen) } label: {
                    Label(ar ? "الشاشة الأصلية" : "Native screen", systemImage: "rectangle.on.rectangle.angled")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 13).padding(.vertical, 7)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                }
                .buttonStyle(KitPress())
                .foregroundStyle(KitTheme.accent)
                .padding(14)
                .transition(.scale.combined(with: .opacity))
                .help(ar ? "العودة إلى الشاشة الأصلية لهذا القسم" : "Back to this section's native screen")
            }
        }
        .navigationTitle(model.signedIn ? model.label(for: id) : ShellBrand.name)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                if !showNative {
                    Button { web.back() } label: { Image(systemName: "chevron.backward") }
                        .disabled(!web.canGoBack).help(ShellLang.t("السابق", "Back"))
                    Button { web.forward() } label: { Image(systemName: "chevron.forward") }
                        .disabled(!web.canGoForward).help(ShellLang.t("التالي", "Forward"))
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if model.canSearch {
                    Button { model.openSearch() } label: { Label(ShellLang.t("بحث سريع", "Quick search"), systemImage: "magnifyingglass") }
                        .help(ShellLang.t("بحث سريع في نهج (⌘K)", "Quick search in NAHJ (⌘K)"))
                }
                if !showNative {
                    Button { web.reload() } label: { Label(ShellLang.t("تحديث", "Reload"), systemImage: "arrow.clockwise") }
                        .help(ShellLang.t("تحديث الصفحة (⌘R)", "Reload the page (⌘R)"))
                }
            }
        }
        // Leaving a section gives its native screen back the next time; an opened page search keeps the page.
        .onChange(of: model.active) { new in
            let keep = native.webForced.filter { $0 == new }
            if keep != native.webForced { native.webForced = keep }
        }
    }

    private func backToNative(_ screen: NahjScreen) {
        withAnimation(reduceMotion ? nil : KitMotion.quick) { _ = native.webForced.remove(screen.root) }
        NotificationCenter.default.post(name: .nahjReturnedFromPage, object: nil)
    }
}

/// A native screen in the detail pane. The page stays underneath (it carries the session); this wires what the
/// screen may ask of the window: an approval's decision sheet, «افتح في الويب», another section.
struct MacHost<Content: View>: View {
    let screen: NahjScreen
    @ViewBuilder var native: () -> Content

    @ObservedObject private var model = ShellModel.shared
    @ObservedObject private var data = NahjNative.shared
    @StateObject private var actions = NahjHostActions()
    @State private var sheetApproval: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        native()
            .environmentObject(actions)
            .environment(\.layoutDirection, data.arabic ? .rightToLeft : .leftToRight)
            .environment(\.locale, KitConfig.locale(english: !data.arabic))
            .background(KitTheme.background.ignoresSafeArea())
            .kitPageEnter()
            .onAppear {
                actions.openPage = { withAnimation(reduceMotion ? nil : KitMotion.quick) { _ = data.webForced.insert(screen.root) } }
                actions.openApprovalSheet = { id in sheetApproval = id }
                actions.goTo = { id in model.open(id) }
                takePageApproval()
            }
            // The page opened an approval by itself (its bell, its command palette): shown natively, closed there.
            .onChange(of: data.pageApproval) { _ in takePageApproval() }
            .onChange(of: data.deepApproval) { _ in takePageApproval() }
            .sheet(item: Binding(get: { sheetApproval.map(NahjSheetID.init) }, set: { sheetApproval = $0?.id })) { item in
                NahjApprovalSheet(approvalID: item.id)
                    .environment(\.layoutDirection, data.arabic ? .rightToLeft : .leftToRight)
                    .environment(\.locale, KitConfig.locale(english: !data.arabic))
                    .frame(minWidth: 520, idealWidth: 600, maxWidth: 760, minHeight: 520, idealHeight: 660, maxHeight: 900)
                    .tint(KitTheme.accent)
            }
    }

    private func takePageApproval() {
        let deep = data.deepApproval
        guard model.active == screen.root, let id = deep ?? data.pageApproval, sheetApproval != id else { return }
        sheetApproval = id
        if deep != nil { data.consumeDeepApproval() } else { data.closePageApproval() }
    }
}

// MARK: - States and small pieces

/// The page could not be reached: said plainly, with the way back.
struct MacFailure: View {
    let message: String
    let arabic: Bool
    let retry: () -> Void
    var body: some View {
        ZStack {
            KitBackdrop()
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 40, weight: .light)).foregroundStyle(KitTheme.accent)
                    .frame(width: 92, height: 92)
                    .background(Circle().fill(KitTheme.accent.opacity(0.10)))
                Text(message).font(.system(.title2, design: .rounded).weight(.bold)).multilineTextAlignment(.center)
                Text(arabic ? "تحقّق من اتصالك ثم أعد المحاولة. ما قرأتَه سابقاً يبقى محفوظاً على هذا الجهاز."
                            : "Check your connection and try again. What you read before stays saved on this Mac.")
                    .font(.callout).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
                Button(action: retry) {
                    Label(arabic ? "أعد المحاولة" : "Try again", systemImage: "arrow.clockwise").padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).tint(KitTheme.brand)
                .keyboardShortcut(.defaultAction)
            }
            .padding(32)
        }
        .accessibilityElement(children: .contain)
    }
}

/// ⌘F: find in the page on screen.
struct MacFindBar: View {
    let host: MacWebHost
    let close: () -> Void
    @State private var text = ""
    @State private var missing = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(KitTheme.textSecondary)
            TextField(ShellLang.t("ابحث في الصفحة", "Find in page"), text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit { search(backwards: false) }
                .frame(minWidth: 160, maxWidth: 280)
            if missing {
                Text(ShellLang.t("لا نتائج", "No matches")).font(.caption).foregroundStyle(KitTheme.warning)
            }
            Button { search(backwards: true) } label: { Image(systemName: "chevron.up") }
                .help(ShellLang.t("السابق", "Previous")).disabled(text.isEmpty)
            Button { search(backwards: false) } label: { Image(systemName: "chevron.down") }
                .help(ShellLang.t("التالي", "Next")).disabled(text.isEmpty)
            Button(ShellLang.t("تم", "Done")) { host.clearFind(); close() }
                .keyboardShortcut(.cancelAction)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        .padding(.top, 8).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .onAppear { focused = true }
        .onChange(of: text) { _ in missing = false }
    }

    private func search(backwards: Bool) {
        host.find(text, backwards: backwards) { found in missing = !found }
    }
}

/// A quiet line after a download, with the way to the file.
struct MacNoticeBar: View {
    @ObservedObject var host: MacWebHost
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            if let notice = host.notice {
                HStack(spacing: 10) {
                    Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "arrow.down.circle.fill")
                        .foregroundStyle(notice.isError ? KitTheme.warning : KitTheme.success)
                    Text(notice.text).font(.callout).lineLimit(1).truncationMode(.middle)
                    if let file = notice.file {
                        Button(ShellLang.t("إظهار في Finder", "Show in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                            host.notice = nil
                        }
                        .buttonStyle(.link)
                    }
                    Button { host.notice = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).help(ShellLang.t("إغلاق", "Dismiss"))
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: notice.id) {
                    try? await Task.sleep(nanoseconds: 7_000_000_000)
                    if !Task.isCancelled, host.notice?.id == notice.id { host.notice = nil }
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.86), value: host.notice)
    }
}
