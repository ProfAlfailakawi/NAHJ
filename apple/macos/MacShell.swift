import AppKit
import SwiftUI
import WebKit
import Combine

// MARK: - The Mac shell's model
//
// Same contract as the iOS shell (apple/ios/App/App/NativeShell.swift): the page publishes its own destinations for
// the signed-in account (`window.__nativeNav`) and a small read-only snapshot (`window.__nativeData`); the shell
// lists them and, when one is chosen, presses the page's own control. Roles, routes and rules stay in the page and
// the server. The shared native screens (apple/ios/App/App/Screens) reach the server through this one web view.

@MainActor
final class ShellModel: ObservableObject {
    static let shared = ShellModel()

    /// The single web view of the app (named as on iOS, where it is the Capacitor bridge controller).
    let bridge = MacWebHost()

    @Published private(set) var destinations: [ShellNavItem] = []
    @Published private(set) var active: String?
    @Published private(set) var canSearch = false
    @Published var pageReady = false
    @Published private(set) var english = false
    @Published private(set) var themeChoice = MacTheme.stored
    @Published var request: ShellRequest?

    var signedIn: Bool { !destinations.isEmpty }

    /// Destinations grouped as the page groups them, in order.
    func grouped(_ list: [ShellNavItem]) -> [(title: String, items: [ShellNavItem])] {
        var out: [(title: String, items: [ShellNavItem])] = []
        for item in list {
            if let i = out.firstIndex(where: { $0.title == item.group }) { out[i].items.append(item) }
            else { out.append((item.group, [item])) }
        }
        return out
    }

    func label(for id: String) -> String {
        if id == ShellScript.accountID { return ShellLang.t("الحساب والإعدادات", "Account & settings") }
        if id == ShellScript.searchID { return ShellLang.t("بحث سريع", "Quick search") }
        return destinations.first { $0.id == id }?.label ?? ShellBrand.name
    }

    private var pending: [() -> Void] = []

    private init() {
        NahjConfig.install()   // colours and addresses, before the web view reads them
        MacTheme.apply(themeChoice)
        bridge.start()
    }

    // MARK: Page → native

    func receive(_ body: Any) {
        guard let dict = body as? [String: Any] else { return }
        if (dict["kind"] as? String) == "ready" {
            if !pageReady { pageReady = true }
            // A loaded page starts without the hook: the window toolbar's search is always on screen in split.
            if ShellScript.placement == .split { runPage(Self.splitSearchJS(true)) }
            return
        }
        let wasSignedIn = signedIn
        NahjNative.shared.receive(data: NPageData.decode(dict["data"]))
        let list: [ShellNavItem] = (dict["dock"] as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? String, !id.isEmpty, !MacWebPolicy.hiddenDestinations.contains(id) else { return nil }
            return ShellNavItem(id: id, label: (d["label"] as? String) ?? id, badge: (d["badge"] as? Int) ?? 0,
                                symbol: (d["symbol"] as? String) ?? "square.grid.2x2",
                                tab: (d["tab"] as? Bool) ?? false, group: (d["group"] as? String) ?? "")
        }
        let english = ((dict["data"] as? [String: Any])?["locale"] as? String) == "en"
        if english != self.english { self.english = english; ShellLang.english = english }
        adoptPageTheme(dict["themePref"] as? String)
        let search = (dict["search"] as? Bool) ?? false
        if search != canSearch { canSearch = search }
        if list != destinations { destinations = list }
        let a = dict["active"] as? String
        if a != active { active = a }
        // Inside the shell the page hides its own rail (the sidebar is native); signed out it is shown bare.
        let placement: ShellPlacement = signedIn ? .split : .bare
        if ShellScript.placement != placement {
            ShellScript.placement = placement
            runPage("window.__nativeShell && window.__nativeShell.place(\(Self.quote(placement.rawValue)))")
            runPage(Self.splitSearchJS(placement == .split))
        }
        if !wasSignedIn && signedIn {
            pageReady = true
            let queue = pending
            pending = []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { queue.forEach { $0() } }
        }
    }

    /// The Mac window toolbar always draws search beside the page in split, so the page's top-bar copy steps aside
    /// (`html[data-split-sidebar]`, signature.css), the same hook the iPhone/iPad split view sets while its sidebar shows.
    static func splitSearchJS(_ on: Bool) -> String {
        on ? "document.documentElement.setAttribute('data-split-sidebar','1')"
           : "document.documentElement.removeAttribute('data-split-sidebar')"
    }

    // MARK: Theme — تلقائي / نهاري / ليلي (the page applies and remembers it; the window follows)

    private func adoptPageTheme(_ pref: String?) {
        let p = MacTheme.clean(pref)
        guard p != themeChoice else { return }
        themeChoice = p
        MacTheme.store(p)
        MacTheme.apply(p)
    }

    func setTheme(_ pref: String) {
        let p = MacTheme.clean(pref)
        themeChoice = p
        MacTheme.store(p)
        MacTheme.apply(p)
        runPage("window.__nativeShell && window.__nativeShell.theme(\(Self.quote(p)))")
    }

    // MARK: Native → page

    func openDestination(_ id: String) {
        if id == ShellScript.accountID { runPage("window.__nativeShell && window.__nativeShell.account()") }
        else if id == ShellScript.searchID { openSearch() }
        else { runPage("window.__nativeShell && window.__nativeShell.dock(\(Self.quote(id)))") }
    }

    /// The page's own quick search (its command palette). It is drawn by the page, so the page comes forward.
    func openSearch() {
        if let active { NahjNative.shared.webForced.insert(active) }
        runPage("window.__nativeShell && window.__nativeShell.search()")
    }

    /// A destination asked for from outside the page (menu bar, ⌘ number, a native screen's link).
    func open(_ id: String) { whenSignedIn { self.openDestination(id) } }

    func whenSignedIn(_ action: @escaping () -> Void) {
        if signedIn { action() } else { pending.append(action) }
    }

    func runPage(_ js: String) {
        bridge.webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    static func quote(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let arr = String(decoding: data, as: UTF8.self)
        return String(arr.dropFirst().dropLast())
    }
}

// MARK: - Theme storage and the window's appearance

@MainActor
enum MacTheme {
    static let key = "mac.theme"
    static func clean(_ raw: String?) -> String { ["auto", "light", "dark"].contains(raw ?? "") ? raw! : "auto" }
    static var stored: String { clean(UserDefaults.standard.string(forKey: key)) }
    static func store(_ pref: String) { UserDefaults.standard.set(pref, forKey: key) }
    /// «تلقائي» leaves the app unspecified, so the windows and the page's prefers-color-scheme follow the Mac.
    static func apply(_ pref: String) {
        let appearance: NSAppearance? = pref == "dark" ? NSAppearance(named: .darkAqua) : pref == "light" ? NSAppearance(named: .aqua) : nil
        if NSApp?.appearance != appearance { NSApp?.appearance = appearance }
    }
}

// MARK: - What the shared screens name but only iOS has

/// Widgets, Spotlight entries and Handoff belong to the iOS app. The shared Today screen reports to this type after every
/// load; on the Mac the one thing kept is the Live Activity's reading, for the menu bar (a count and the highest risk).
@MainActor
final class NahjCompanion: ObservableObject {
    static let shared = NahjCompanion()
    @Published private(set) var live: NahjLiveState?
    @Published private(set) var readAt: Date?
    func update(_ briefing: NahjBriefing?) {}
    func index(_ items: [NahjSpotItem]) {}
    func updateLive(_ state: NahjLiveState?, newest: Date? = nil) { live = state; readAt = Date(); badge() }
    /// Signed out or another account: nothing of the last person stays in the menu bar or on the Dock.
    func forget() { live = nil; readAt = nil; badge() }

    private func badge() { NSApp?.dockTile.badgeLabel = NahjLiveMenu.label(live) }
}

/// The shared screens ask for iOS's large / inline title. A Mac window has one title style: accepted and ignored.
enum MacTitleDisplayMode { case automatic, inline, large }
extension View {
    func navigationBarTitleDisplayMode(_ mode: MacTitleDisplayMode) -> some View { self }
}
