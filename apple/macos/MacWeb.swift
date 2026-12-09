import AppKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers

// MARK: - The app's one web view, with what a Mac window owes a web page
//
// A bare WKWebView on macOS silently drops much of what a browser does: JavaScript dialogs, file pickers, popups,
// downloads and window.print() all need the app to answer. This host answers each of them inside the same window:
//   · alert / confirm / prompt        → sheets with Arabic (or English) buttons;
//   · <input type=file>               → the system open panel;
//   · window.open / target=_blank     → نهج's own pages open in a child window (so `w.print()` works); other sites
//                                        go to the default browser;
//   · downloads                       → a save panel that starts in Downloads, then a quiet confirmation;
//   · window.print()                  → the system print panel, for the frame that asked;
//   · camera / microphone             → refused: نهج's pages do not use them inside the Apple apps.
// Main-frame navigations are held to نهج's own host (MacWebPolicy); everything else leaves for the default browser.

@MainActor
final class MacWebHost: NSObject, ObservableObject {
    @Published private(set) var loading = true
    @Published private(set) var progress: Double = 0
    @Published private(set) var failure: String?
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    /// A quiet line under the window after a download (and the file, to reveal it).
    @Published var notice: MacNotice?

    /// Optional, as on iOS (the shared transport reads `bridge.webView`).
    private(set) var webView: WKWebView?
    private var observers: [NSKeyValueObservation] = []
    private var popups: [MacPopup] = []
    private var downloads: [ObjectIdentifier: URL] = [:]
    private var started = false

    static let lastURLKey = "mac.lastURL"
    static let restoreKey = "mac.restoreLastPage"
    static let macHandler = "nahjMac"

    func start() {
        guard !started else { return }
        started = true
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = "NahjMac"
        // No windows without a user gesture; `createWebViewWith` below also decides what a window may show.
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = true
        let content = configuration.userContentController
        installPageScript(on: content)

        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 760), configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true
        view.underPageBackgroundColor = NSColor(KitTheme.background)
        #if DEBUG
        view.isInspectable = true
        #endif
        webView = view
        ShellScript.install(on: view)

        observers = [
            view.observe(\.estimatedProgress, options: [.new]) { [weak self] v, _ in
                let value = v.estimatedProgress
                Task { @MainActor in self?.progress = value }
            },
            view.observe(\.canGoBack, options: [.new]) { [weak self] v, _ in
                let value = v.canGoBack
                Task { @MainActor in self?.canGoBack = value }
            },
            view.observe(\.canGoForward, options: [.new]) { [weak self] v, _ in
                let value = v.canGoForward
                Task { @MainActor in self?.canGoForward = value }
            },
            view.observe(\.url, options: [.new]) { v, _ in
                // The page the person is on, for the next launch (نهج's own https pages only).
                guard let url = v.url, MacWebPolicy.isApp(url) else { return }
                UserDefaults.standard.set(url.absoluteString, forKey: MacWebHost.lastURLKey)
            },
        ]

        let defaults = UserDefaults.standard
        let restore = defaults.object(forKey: Self.restoreKey) == nil || defaults.bool(forKey: Self.restoreKey)
        load(restore ? MacWebPolicy.restorable(defaults.string(forKey: Self.lastURLKey)) ?? MacWebPolicy.home : MacWebPolicy.home)
    }

    private func load(_ url: URL) {
        failure = nil
        loading = true
        webView?.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 45))
    }

    func loadHome() { load(MacWebPolicy.home) }
    func retry() {
        if let url = webView?.url, MacWebPolicy.isApp(url) { failure = nil; loading = true; webView?.reload() } else { loadHome() }
    }
    func reload() { if failure == nil { webView?.reload() } else { retry() } }
    func back() { if webView?.canGoBack == true { webView?.goBack() } }
    func forward() { if webView?.canGoForward == true { webView?.goForward() } }
    func openInBrowser() { NSWorkspace.shared.open(webView?.url.flatMap { MacWebPolicy.isApp($0) ? $0 : nil } ?? MacWebPolicy.home) }

    // MARK: Find in page (⌘F)

    func find(_ text: String, backwards: Bool = false, done: @escaping (Bool) -> Void) {
        guard let webView, !text.isEmpty else { done(false); return }
        let c = WKFindConfiguration()
        c.backwards = backwards
        c.wraps = true
        c.caseSensitive = false
        webView.find(text, configuration: c) { result in done(result.matchFound) }
    }

    func clearFind() {
        webView?.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges()", completionHandler: nil)
    }

    // MARK: Print

    fileprivate func printFrame(of view: WKWebView?) {
        guard let view = view ?? webView, let window = view.window else { return }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo.shared
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        let operation = view.printOperation(with: info)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        // Without a frame the operation's view has no size and the panel shows blank pages.
        operation.view?.frame = view.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    func printPage() { printFrame(of: webView) }

    /// The page learns it is inside the Mac app (it hides prices and plans there, as inside the iOS app), and
    /// window.print() — a silent no-op in WKWebView — reaches the print panel. Top documents only.
    fileprivate func installPageScript(on content: WKUserContentController) {
        content.add(MacMessages(host: self), name: Self.macHandler)
        content.addUserScript(WKUserScript(source: Self.pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    /// Print only for the main frame of the app's main web view or of a window نهج's page opened.
    fileprivate func mayPrint(from view: WKWebView?, mainFrame: Bool) -> Bool {
        guard mainFrame, let view else { return false }
        return view === webView || popups.contains { $0.webView === view }
    }

    fileprivate static let pageScript = #"""
    (function () {
      try { window.__nahjMacApp = true; } catch (e) {}
      var MH = window.webkit && window.webkit.messageHandlers;
      if (!MH || !MH.nahjMac) return;
      window.print = function () { try { MH.nahjMac.postMessage({ kind: 'print' }); } catch (e) {} };
    })();
    """#

    // MARK: Words

    fileprivate static func say(_ ar: String, _ en: String) -> String { ShellLang.t(ar, en) }

    fileprivate func window(for view: WKWebView) -> NSWindow? { view.window ?? webView?.window ?? NSApp.keyWindow }

    fileprivate func closePopup(_ popup: MacPopup) {
        popups.removeAll { $0 === popup }
    }
}

struct MacNotice: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var file: URL?
    var isError = false
}

/// Messages from the page to the Mac host (a closed list: print only).
private final class MacMessages: NSObject, WKScriptMessageHandler {
    weak var host: MacWebHost?
    init(host: MacWebHost) { self.host = host }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any], (dict["kind"] as? String) == "print" else { return }
        let view = message.webView
        let mainFrame = message.frameInfo.isMainFrame
        Task { @MainActor [weak host] in
            guard let host, host.mayPrint(from: view, mainFrame: mainFrame), let view else { return }
            host.printFrame(of: view)
        }
    }
}

// MARK: - Navigation

extension MacWebHost: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        // The page asked for a download (<a download>, a blob it built).
        if action.shouldPerformDownload { decisionHandler(.download, preferences); return }
        let isPopup = webView !== self.webView
        // No target frame = target=_blank / window.open: it would be a main frame of its own.
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        switch MacWebPolicy.decide(action.request.url, isMainFrame: mainFrame, inPopup: isPopup) {
        case .allow:
            decisionHandler(.allow, preferences)
        case .external:
            if let url = action.request.url { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel, preferences)
        case .cancel:
            decisionHandler(.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        // What the web view cannot show (a spreadsheet, an archive) or the server marks as an attachment is saved.
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        if !response.canShowMIMEType || disposition.hasPrefix("attachment") { decisionHandler(.download); return }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        loading = true
        failure = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        loading = false
        failure = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        record(error, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        record(error, in: webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The page's process was ended by the system (memory): bring the page back instead of a blank pane.
        if webView === self.webView { webView.reload() }
    }

    private func record(_ error: Error, in webView: WKWebView) {
        guard webView === self.webView else { return }
        let e = error as NSError
        // A cancelled load (a new navigation replaced it) or a navigation that became a download is not a failure.
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { loading = false; return }
        if e.domain == "WebKitErrorDomain" && (e.code == 102 || e.code == 204) { loading = false; return }
        loading = false
        let offline = e.domain == NSURLErrorDomain && [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
                                                        NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorDataNotAllowed].contains(e.code)
        failure = offline ? Self.say("لا يوجد اتصال بالإنترنت.", "No internet connection.")
                          : Self.say("تعذّر الوصول إلى نهج الآن.", "NAHJ can't be reached right now.")
        if !ShellModel.shared.pageReady { ShellModel.shared.pageReady = true }
    }
}

// MARK: - Dialogs, file pickers, popups, capture

extension MacWebHost: WKUIDelegate {
    private func alert(_ message: String, in view: WKWebView, buttons: [String], field: NSTextField? = nil,
                       done: @escaping (NSApplication.ModalResponse) -> Void) {
        let alert = NSAlert()
        alert.messageText = ShellBrand.name
        alert.informativeText = message
        alert.alertStyle = .informational
        buttons.forEach { alert.addButton(withTitle: $0) }
        if let field { alert.accessoryView = field; alert.window.initialFirstResponder = field }
        if let window = window(for: view) { alert.beginSheetModal(for: window, completionHandler: done) }
        else { done(alert.runModal()) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor () -> Void) {
        alert(message, in: webView, buttons: [Self.say("حسناً", "OK")]) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor (Bool) -> Void) {
        alert(message, in: webView, buttons: [Self.say("موافق", "OK"), Self.say("إلغاء", "Cancel")]) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = defaultText ?? ""
        alert(prompt, in: webView, buttons: [Self.say("موافق", "OK"), Self.say("إلغاء", "Cancel")], field: field) {
            completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil)
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.prompt = Self.say("اختيار", "Choose")
        let finish: (NSApplication.ModalResponse) -> Void = { completionHandler($0 == .OK ? panel.urls : nil) }
        if let window = window(for: webView) { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Only نهج's own top document may open a window: never a frame inside it, never another site.
        let source = action.sourceFrame
        guard source.isMainFrame, source.securityOrigin.protocol == "https", source.securityOrigin.host.lowercased() == MacWebPolicy.appHost else { return nil }
        let url = action.request.url
        let blank = url == nil || url?.absoluteString.isEmpty == true || url?.absoluteString == "about:blank"
        switch blank ? .allow : MacWebPolicy.decide(url, isMainFrame: true, inPopup: true) {
        case .allow:
            // نهج's own page asked for a window (a printable manual, a report): a real child web view, so the page
            // keeps its `window.open` reference and can write to it, print it and close it.
            // The child never shares the shell's script channel (destinations, sign-in state): it gets its own
            // controller with the Mac page script only (print + the Mac flag).
            let content = WKUserContentController()
            installPageScript(on: content)
            configuration.userContentController = content
            let popup = MacPopup(configuration: configuration, host: self, parent: window(for: webView))
            popups.append(popup)
            return popup.webView
        case .external:
            if let url { NSWorkspace.shared.open(url) }
            return nil
        case .cancel:
            return nil
        }
    }

    func webViewDidClose(_ webView: WKWebView) {
        popups.first { $0.webView === webView }?.close()
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        // No camera / microphone entitlement: نهج's pages do not capture inside the Apple apps.
        decisionHandler(.deny)
    }
}

// MARK: - Downloads

extension MacWebHost: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping @MainActor (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = MacWebPolicy.fileName(suggestedFilename)
        panel.canCreateDirectories = true
        panel.prompt = Self.say("حفظ", "Save")
        let key = ObjectIdentifier(download)
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { completionHandler(nil); return }
            // The panel already asked before replacing; WKDownload refuses a destination that exists.
            try? FileManager.default.removeItem(at: url)
            self?.downloads[key] = url
            completionHandler(url)
        }
        if let window = webView?.window ?? NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: finish) }
        else { finish(panel.runModal()) }
    }

    func downloadDidFinish(_ download: WKDownload) {
        let url = downloads.removeValue(forKey: ObjectIdentifier(download))
        notice = MacNotice(text: Self.say("حُفظ الملف", "File saved") + (url.map { ": " + $0.lastPathComponent } ?? ""), file: url)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: ObjectIdentifier(download))
        if (error as NSError).code == NSURLErrorCancelled { return }
        notice = MacNotice(text: Self.say("تعذّر حفظ الملف.", "The file couldn't be saved."), isError: true)
    }
}

// MARK: - A window the page opened

@MainActor
final class MacPopup: NSObject, NSWindowDelegate {
    let webView: WKWebView
    private let window: NSWindow
    private weak var host: MacWebHost?

    init(configuration: WKWebViewConfiguration, host: MacWebHost, parent: NSWindow?) {
        self.host = host
        let frame = NSRect(x: 0, y: 0, width: 860, height: 680)
        webView = WKWebView(frame: frame, configuration: configuration)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        webView.navigationDelegate = host
        webView.uiDelegate = host
        webView.autoresizingMask = [.width, .height]
        window.title = ShellBrand.name
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 520, height: 420)
        window.contentView = webView
        window.delegate = self
        window.tabbingMode = .disallowed
        if let parent {
            let p = parent.frame
            window.setFrameOrigin(NSPoint(x: p.midX - frame.width / 2, y: p.midY - frame.height / 2))
        } else { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    func windowWillClose(_ notification: Notification) {
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        host?.closePopup(self)
    }
}

// MARK: - SwiftUI

/// The one web view, placed once in the window (it is never created twice and never moved between windows).
struct MacWebView: NSViewRepresentable {
    let host: MacWebHost
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        if let web = host.webView {
            web.removeFromSuperview()
            web.frame = container.bounds
            web.autoresizingMask = [.width, .height]
            container.addSubview(web)
        }
        return container
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        guard let web = host.webView, web.superview !== nsView else { return }
        web.removeFromSuperview()
        web.frame = nsView.bounds
        web.autoresizingMask = [.width, .height]
        nsView.addSubview(web)
    }
}
