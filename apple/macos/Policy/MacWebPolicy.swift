import Foundation

// MARK: - What the Mac app's web view may open (pure rules; unit-tested in apple/NativeTests)
//
// The Mac app is نهج's own site in one window. Only MAIN-FRAME navigations are judged here: a page's sub-frames and
// sub-resources are the page's business (its CSP), not the shell's. Everything that is not نهج leaves for the
// person's default browser, so a link can never turn the app's window into a general browser.

enum MacWebPolicy {
    /// The only host the window itself may show. نهج signs in with e-mail and password on its own server
    /// (POST /api/auth/login): no identity provider, so no googleapis.com / firebaseapp.com in the main frame.
    static let appHost = "nahj-os.web.app"
    static let home = URL(string: "https://nahj-os.web.app")!

    enum Decision: Equatable {
        case allow        // stays in the app's web view
        case external     // handed to the default browser / mail / phone
        case cancel       // dropped
    }

    static func isApp(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == appHost
    }

    /// Schemes the system may be asked to open (never file:, javascript: or a custom app scheme).
    static let externalSchemes: Set<String> = ["http", "https", "mailto", "tel", "sms", "facetime"]

    /// - Parameters:
    ///   - isMainFrame: the navigation replaces the window's own document. `nil` target frames (target=_blank,
    ///     window.open) are passed as `true`: they would become a main frame of their own.
    ///   - inPopup: the web view is a child window opened by the page (print previews): the same rules, plus the
    ///     blank document a popup starts from.
    static func decide(_ url: URL?, isMainFrame: Bool, inPopup: Bool = false) -> Decision {
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }
        if !isMainFrame {
            // A frame inside the page: the page decides what it embeds; only web content, never a local file.
            return ["https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel
        }
        switch scheme {
        case "https":
            return isApp(url) ? .allow : .external
        case "about":
            return (inPopup || url.absoluteString == "about:blank" || url.absoluteString == "about:srcdoc") ? .allow : .cancel
        case "blob":
            // blob:https://nahj-os.web.app/<uuid>: made by the page itself (a report it built).
            return url.absoluteString.lowercased().hasPrefix("blob:https://" + appHost + "/") ? .allow : .cancel
        default:
            return externalSchemes.contains(scheme) ? .external : .cancel
        }
    }

    /// The page the person was on, reopened at launch: نهج's own https pages only, never the bare home page.
    static func restorable(_ saved: String?) -> URL? {
        guard let saved, let url = URL(string: saved), isApp(url) else { return nil }
        let atHome = (url.path.isEmpty || url.path == "/") && (url.fragment ?? "").isEmpty && (url.query ?? "").isEmpty
        return atHome ? nil : url
    }

    /// Sections the Mac app never lists, as on iOS (App Store Guideline 3.1.1 / 3.1.3: no prices, plans or
    /// purchase paths inside the app). The page hides them too once it knows it is inside the Mac app.
    static let hiddenDestinations: Set<String> = ["billing", "owner", "partners"]

    /// A file name safe to offer in a save panel: no path, no control characters, never empty.
    static func fileName(_ suggested: String) -> String {
        let last = suggested.split(whereSeparator: { $0 == "/" || $0 == "\\" || $0 == ":" }).last.map(String.init) ?? ""
        let clean = String(last.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }.map(Character.init))
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        return clean.isEmpty ? "nahj-download" : String(clean.prefix(120))
    }

    /// ⌘1…⌘9: the destination a number opens (nil when there are fewer).
    static func destination(at number: Int, in ids: [String]) -> String? {
        (1...9).contains(number) && number <= ids.count ? ids[number - 1] : nil
    }
}
