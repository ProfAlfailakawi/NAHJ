import AppKit
import SwiftUI

// MARK: - نهج for macOS
//
// A Mac app of its own (not the iPad app on a Mac): one window with نهج's sections in a sidebar, native screens for
// the sections that have them (the same SwiftUI screens and logic as the iOS app, compiled into this target from
// apple/ios/App/App), the page for the rest, a menu bar with keyboard shortcuts, and a Settings window.

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    /// One window: closing it ends the app, so the page (and its session) never lingers without a window.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

@main
struct NahjMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var delegate

    var body: some Scene {
        // `Window`, not `WindowGroup`: the app has one web view, so there is no «New Window» (⌘N) that would
        // take it away from the first one. The system restores the window's frame between launches.
        Window(ShellBrand.name, id: "main") {
            MacRoot()
                .frame(minWidth: 940, minHeight: 620)
        }
        .defaultSize(width: 1280, height: 840)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands { MacCommands() }

        Settings { MacSettings(showsMenuBar: $showsMenuBar) }

        // «طلبات الاعتماد» in the menu bar: how many wait for this person and the highest risk, never a case or an action.
        MenuBarExtra(isInserted: $showsMenuBar) {
            MacApprovalsMenu()
        } label: {
            MacApprovalsMenuLabel()
        }
        .menuBarExtraStyle(.window)
    }

    @State private var showsMenuBar = UserDefaults.standard.object(forKey: "menuBarApprovals") as? Bool ?? true
}

struct MacApprovalsMenuLabel: View {
    @ObservedObject private var companion = NahjCompanion.shared
    var body: some View {
        if let n = NahjLiveMenu.label(companion.live) {
            Label(n, systemImage: "checkmark.shield.fill").labelStyle(.titleAndIcon)
                .accessibilityLabel(NahjLiveMenu.headline(companion.live, arabic: !ShellLang.english))
        } else {
            Image(systemName: "checkmark.shield").accessibilityLabel(NahjLiveMenu.headline(nil, arabic: !ShellLang.english))
        }
    }
}

struct MacApprovalsMenu: View {
    @ObservedObject private var companion = NahjCompanion.shared
    @ObservedObject private var model = ShellModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let arabic = !ShellLang.english
        VStack(alignment: .leading, spacing: 10) {
            if model.signedIn {
                Text(NahjLiveMenu.headline(companion.live, arabic: arabic)).font(.headline)
                if let live = companion.live, live.pending > 0 {
                    Label(NahjLiveMenu.risk(live.risk, arabic: arabic), systemImage: live.risk >= 2 ? "exclamationmark.triangle" : "checkmark.shield")
                        .foregroundStyle(live.risk >= 2 ? Color.orange : Color.secondary)
                    if let since = live.since {
                        Text(ShellLang.t("الأقدم منذ ", "Oldest since ") + since.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if companion.readAt == nil {
                    Text(ShellLang.t("افتح «اليوم» لقراءة الطلبات.", "Open Today to read the requests.")).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(ShellLang.t("سجّل الدخول في نهج", "Sign in to NAHJ")).font(.headline)
            }
            Divider()
            Button(ShellLang.t("افتح «اليوم»", "Open Today")) {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
                model.open("today")
            }
        }
        .padding(14)
        .frame(width: 260)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
    }
}

// MARK: - Menu bar

struct MacCommands: Commands {
    @ObservedObject private var model = ShellModel.shared
    @ObservedObject private var web = ShellModel.shared.bridge
    @ObservedObject private var native = NahjNative.shared
    @ObservedObject private var chrome = MacChrome.shared

    private var nativeOnScreen: Bool {
        guard model.signedIn, let id = model.active, NahjScreen.routed(id) != nil else { return false }
        return !native.webForced.contains(id) && !chrome.finding
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .printItem) {
            Button(ShellLang.t("طباعة…", "Print…")) {
                // The page prints (its own print styles); a native screen's section is the same section on the page.
                if nativeOnScreen, let id = model.active { native.webForced.insert(id) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { web.printPage() }
            }
            .keyboardShortcut("p", modifiers: .command)
        }
        CommandGroup(after: .textEditing) {
            Divider()
            Button(ShellLang.t("بحث في الصفحة…", "Find in Page…")) {
                if nativeOnScreen, let id = model.active { native.webForced.insert(id) }
                chrome.finding = true
            }
            .keyboardShortcut("f", modifiers: .command)
            Button(ShellLang.t("بحث سريع في نهج", "Quick Search in NAHJ")) { model.openSearch() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!model.canSearch)
        }
        CommandGroup(after: .toolbar) {
            Button(ShellLang.t("تحديث", "Refresh")) { refresh() }
                .keyboardShortcut("r", modifiers: .command)
            Divider()
        }
        CommandMenu(ShellLang.t("انتقال", "Go")) {
            // ⌘1…⌘9: the account's own sections, in the page's order.
            ForEach(Array(model.destinations.prefix(9).enumerated()), id: \.element.id) { index, item in
                Button(item.label) { model.open(item.id) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            if model.destinations.count > 9 {
                Divider()
                ForEach(model.destinations.dropFirst(9)) { item in Button(item.label) { model.open(item.id) } }
            }
            if !model.signedIn {
                Text(ShellLang.t("ادخل لتظهر أقسامك", "Sign in to see your sections"))
            }
            Divider()
            Button(ShellLang.t("السابق", "Back")) { web.back() }
                .keyboardShortcut("[", modifiers: .command).disabled(!web.canGoBack || nativeOnScreen)
            Button(ShellLang.t("التالي", "Forward")) { web.forward() }
                .keyboardShortcut("]", modifiers: .command).disabled(!web.canGoForward || nativeOnScreen)
            Button(ShellLang.t("الصفحة الرئيسية", "Home")) { web.loadHome() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Divider()
            Button(ShellLang.t("الحساب والإعدادات في نهج", "Account & Settings in NAHJ")) { model.open(ShellScript.accountID) }
                .disabled(!model.signedIn)
            Button(ShellLang.t("افتح في المتصفح", "Open in Browser")) { web.openInBrowser() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }
    }

    /// A native screen reads its lists again (and the page with it); the page itself reloads.
    private func refresh() {
        if nativeOnScreen { native.dataChanged() } else { web.reload() }
    }
}

// MARK: - Settings (⌘,)

struct MacSettings: View {
    @ObservedObject private var model = ShellModel.shared
    @AppStorage(MacWebHost.restoreKey) private var restore = true
    @Binding var showsMenuBar: Bool

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        Form {
            Section {
                Picker(ShellLang.t("المظهر", "Appearance"), selection: Binding(get: { model.themeChoice }, set: { model.setTheme($0) })) {
                    Text(ShellLang.t("تلقائي", "Auto")).tag("auto")
                    Text(ShellLang.t("نهاري", "Light")).tag("light")
                    Text(ShellLang.t("ليلي", "Dark")).tag("dark")
                }
                .pickerStyle(.segmented)
                Text(ShellLang.t("«تلقائي» يتبع مظهر هذا الجهاز. الاختيار نفسه يُطبَّق على الصفحة ويُحفظ فيها.",
                                 "Auto follows this Mac. The same choice is applied to the page and remembered there."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Toggle(ShellLang.t("عند الفتح: عُد إلى آخر قسم كنت فيه", "On launch: return to the last section I was in"), isOn: $restore)
                Toggle(ShellLang.t("أظهر طلبات الاعتماد في شريط القوائم (عددها وأعلى خطورة فقط)", "Show approvals in the menu bar (count and highest risk only)"), isOn: $showsMenuBar)
            }
            Section {
                LabeledContent(ShellLang.t("اللغة", "Language")) {
                    Text(model.english ? "English" : "العربية")
                }
                Text(ShellLang.t("لغة التطبيق تتبع لغة نهج التي تختارها من الصفحة.", "The app follows the language you choose in NAHJ's page."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button(ShellLang.t("الحساب والإعدادات في نهج", "Account & settings in NAHJ")) {
                    model.open(ShellScript.accountID)
                    NSApp.windows.first { $0.identifier?.rawValue.contains("main") == true }?.makeKeyAndOrderFront(nil)
                }
                .disabled(!model.signedIn)
            }
            Section {
                LabeledContent(ShellLang.t("الإصدار", "Version")) {
                    Text(version).monospacedDigit().environment(\.layoutDirection, .leftToRight)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .tint(KitTheme.accent)
        .onChange(of: showsMenuBar) { value in
            UserDefaults.standard.set(value, forKey: "menuBarApprovals")
        }
        .environment(\.layoutDirection, model.english ? .leftToRight : .rightToLeft)
        .environment(\.locale, KitConfig.locale(english: model.english))
    }
}
