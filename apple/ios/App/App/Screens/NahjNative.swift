import SwiftUI
import WebKit
import Combine

// MARK: - نهج's identity for the shared kit

enum NahjConfig {
    /// The address the web view loads (capacitor.config.json `server.url`): the app's own server.
    static let baseURL: URL = {
        if let url = Bundle.main.url(forResource: "capacitor.config", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let s = (o["server"] as? [String: Any])?["url"] as? String, let u = URL(string: s) { return u }
        return URL(string: "https://nahj-os.web.app")!
    }()

    /// Call once at launch, before anything reads `KitConfig.current` or `KitTheme`.
    /// The colours are the app's own (ShellAccent / ShellBackground) and the page's tokens
    /// (src/index.css and visual-wave.css: --white, --ink, --muted, --line, --moss-dark, --amber-ink…), not new ones.
    static func install() {
        KitConfig.current = KitConfig(
            appName: "نهج", baseURL: baseURL,
            accentLight: "#2F6B55", accentDark: "#7FC4A6",
            backgroundLight: "#F4F1E8", backgroundDark: "#14130F", cacheNamespace: "nahj",
            identityPath: "/api/auth/me", identityKeyPath: ["account", "id"],
            loginPath: "/api/auth/login", logoutPath: "/api/auth/logout", sessionCookieName: "nahj_session",
            sessionCookieAliases: ["__session"])
        KitTheme.palette = KitPalette(
            surface: ("#FFFDF7", "#1F1E19"), surfaceRaised: ("#EBE6D8", "#2A2820"),
            separator: ("#DED7C6", "#3A382F"),
            textPrimary: ("#10251F", "#ECE8DC"), textSecondary: ("#4F5953", "#AAA596"),
            success: ("#205D4B", "#86CDB0"), warning: ("#8A5A12", "#ECC07E"),
            danger: ("#B2392E", "#F3A79C"), info: ("#3F58C4", "#B0BDF6"))
    }
}

// MARK: - Requests travel through the page

/// Every native request is made by the page itself (`window.fetch` in the web view), not by a second network
/// stack. The session is an HttpOnly cookie and the CSRF token is the page's own double-submit cookie: going through the
/// page keeps both exactly where they are (the app never reads either), and a renewed session needs no bridge.
/// Sign-in, the live atlas, print, downloads and every screen that is not native stay in the page.
final class NahjWebTransport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host, host == KitConfig.current.baseURL.host else { return false }
        return request.value(forHTTPHeaderField: "X-Kit-Direct") == nil
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { work?.cancel() }

    private var work: Task<Void, Never>?

    override func startLoading() {
        let request = self.request
        work = Task { [weak self] in
            let outcome = await Self.run(request)
            guard let self, !Task.isCancelled else { return }
            switch outcome {
            case .failure(let code):
                self.client?.urlProtocol(self, didFailWithError: URLError(code))
            case .success(let status, let type, let data):
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                               headerFields: ["Content-Type": type])!
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    enum Outcome { case success(Int, String, Data); case failure(URLError.Code) }

    static func body(of request: URLRequest) -> String? {
        if let d = request.httpBody { return String(decoding: d, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data(); var buffer = [UInt8](repeating: 0, count: 8192)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Only these travel from native; the page adds its own (CSRF token, X-NAHJ-Lang) on top.
    static let forwardedHeaders: Set<String> = ["accept", "content-type"]

    @MainActor
    static func run(_ request: URLRequest) async -> Outcome {
        guard let url = request.url, let webView = ShellModel.shared.bridge.webView else { return .failure(.notConnectedToInternet) }
        var headers: [String: String] = [:]
        for (k, v) in request.allHTTPHeaderFields ?? [:] where forwardedHeaders.contains(k.lowercased()) { headers[k] = v }
        let path = (url.path.isEmpty ? "/" : url.path) + (url.query.map { "?" + $0 } ?? "")
        let args: [String: Any] = [
            "method": request.httpMethod ?? "GET", "path": path, "headers": headers,
            "body": body(of: request).map { $0 as Any } ?? NSNull(),
            "host": url.host ?? "", "timeout": max(5, request.timeoutInterval)
        ]
        do {
            let any = try await webView.callAsyncJavaScript(script, arguments: args, in: nil, contentWorld: .page)
            guard let d = any as? [String: Any], let status = (d["status"] as? NSNumber)?.intValue else { return .failure(.networkConnectionLost) }
            switch status {
            case -1: return .failure(.notConnectedToInternet)
            case -2: return .failure(.timedOut)
            case -3: return .failure(.networkConnectionLost)
            default:
                return .success(status, (d["type"] as? String) ?? "application/json", Data(((d["text"] as? String) ?? "").utf8))
            }
        } catch {
            // The page was navigating or reloading while we asked.
            return .failure(.networkConnectionLost)
        }
    }

    /// Runs inside the page, with the page's own credentials: the session cookie and the headers the page publishes
    /// through `window.__nativeAuth` (src/native/nativeData.ts: the CSRF token and the UI language). They are applied
    /// here and never returned to Swift.
    static let script = #"""
    if (location.hostname !== host) return { status: -1 };
    const h = Object.assign({}, headers);
    try { const a = window.__nativeAuth; if (a && typeof a.headers === 'function') Object.assign(h, a.headers()); } catch (e) {}
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), timeout * 1000);
    try {
      const init = { method: method, headers: h, credentials: 'include', cache: 'no-store', signal: ctl.signal };
      if (body !== null && method !== 'GET' && method !== 'HEAD') init.body = body;
      const r = await fetch(path, init);
      const text = await r.text();
      return { status: r.status, type: r.headers.get('content-type') || 'application/json', text: text };
    } catch (e) {
      return { status: (e && e.name === 'AbortError') ? -2 : -3 };
    } finally { clearTimeout(timer); }
    """#
}

// MARK: - The page, as the native screens see it

extension Notification.Name {
    /// A native action changed what the lists show (a decision, a take-over, an answered question): screens read again.
    static let nahjDataChanged = Notification.Name("NahjDataChanged")
    /// The person came back from the page to a native screen: what they did there may have changed the readings.
    static let nahjReturnedFromPage = Notification.Name("NahjReturnedFromPage")
}

@MainActor
final class NahjNative: ObservableObject {
    static let shared = NahjNative()

    let session: KitSession
    /// Who the page says is signed in (nil: a visitor, or the page has not said yet).
    @Published private(set) var account: String?
    @Published private(set) var role: String?
    /// The page's language: the native screens speak it too.
    @Published private(set) var arabic = true
    /// An approval the page opened by itself (a push tap, the bell, the command palette): the native screen shows it.
    @Published private(set) var pageApproval: String?
    /// An approval a Spotlight result or a Handoff asked for: shown by the Today screen like one the page opened.
    @Published private(set) var deepApproval: String?
    @Published private(set) var demo = false
    /// The page has published its data at least once (so «visitor» is a fact, not a wait).
    @Published private(set) var settled = false

    /// Native destinations whose person chose «افتح في الويب»: the page is on screen there, not the native bar.
    @Published var webForced: Set<String> = []

    /// The destination shows a native navigation bar of its own (which carries the sidebar toggle in a split view).
    func hasNativeBar(for id: String?) -> Bool {
        guard let id, NahjScreen.routed(id) != nil else { return false }
        return !webForced.contains(id)
    }

    private var sawSignedIn = false
    private static let lastAccountKey = "nahj.native.lastAccount"
    private var expiry: AnyCancellable?

    var api: KitAPI { session.api }
    var store: KitStore { session.store }

    init() {
        NahjConfig.install()
        let cfg = URLSessionConfiguration.default
        cfg.protocolClasses = [NahjWebTransport.self] + (cfg.protocolClasses ?? [])
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = KitSession(config: KitConfig.current, configuration: cfg)
        // The last signed-in person keeps their folder until the page says otherwise.
        if let last = UserDefaults.standard.string(forKey: Self.lastAccountKey) { store.identity = last; account = last }
        // A 401 on a native request: the page learns it too, so it shows its own sign-in instead of a stale screen.
        expiry = NotificationCenter.default.publisher(for: KitSession.didExpire).sink { [weak self] _ in
            Task { @MainActor in self?.refreshPage() }
        }
    }

    /// Called by the shell every time the page publishes.
    func receive(data: NPageData?) {
        guard let data else { return }
        if arabic != data.arabic { arabic = data.arabic }
        KitConfig.english = !data.arabic
        if role != data.role { role = data.role }
        if demo != data.demo { demo = data.demo }
        if pageApproval != data.approval { pageApproval = data.approval }
        adopt(account: data.authenticated ? data.account : nil)
        // The Home Screen widgets' key follows the person and their role (asked only when that changes).
        #if os(iOS)
        if data.authenticated { NahjWidgetLink.shared.update(account: data.account, role: data.role, arabic: data.arabic, demo: data.demo) }
        #endif
        // The push-to-start registration follows who is signed in (the kit sends it only when it changed).
        #if os(iOS)
        if data.authenticated { NahjLive.refresh() }
        #endif
        if !settled { settled = true }
    }

    /// A different person than the last one never sees the last one's readings: that folder is erased at once.
    /// A visitor reading (also what the page says for a moment at launch) hides the cache without erasing it,
    /// unless this very run saw the person signed in: then it is a real sign-out and nothing is left behind.
    private func adopt(account next: String?) {
        if let next {
            if let old = UserDefaults.standard.string(forKey: Self.lastAccountKey), old != next { store.eraseAll(); NahjCompanion.shared.forget() }
            store.identity = next
            UserDefaults.standard.set(next, forKey: Self.lastAccountKey)
            sawSignedIn = true
            if account != next { account = next }
        } else {
            if sawSignedIn {
                store.eraseAll()
                NahjCompanion.shared.forget()
                UserDefaults.standard.removeObject(forKey: Self.lastAccountKey)
                sawSignedIn = false
            }
            store.identity = nil
            if account != nil { account = nil }
        }
    }

    var isSignedIn: Bool { account != nil }

    func requestApproval(_ id: String) {
        let seg = NahjPath.segment(id)
        deepApproval = seg.isEmpty ? nil : seg
        // Web-first: the page's own decision dialog opens it (the same reason rules and server checks apply).
        guard !seg.isEmpty, NahjScreen.routed(NahjScreen.today.rawValue) == nil else { return }
        let js = "window.__nativeShell && window.__nativeShell.data('openApproval', " + (String(data: (try? JSONSerialization.data(withJSONObject: [seg])) ?? Data("[\"\"]".utf8), encoding: .utf8).map { String($0.dropFirst().dropLast()) } ?? "\"\"") + ")"
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            ShellModel.shared.runPage(js)
        }
    }
    func consumeDeepApproval() { deepApproval = nil }

    // MARK: Native -> page (a closed list of safe actions the page offers)

    /// The native sheet took over the approval the page had opened: the page's own dialog closes.
    func closePageApproval() {
        ShellModel.shared.runPage("window.__nativeShell && window.__nativeShell.data('closeApproval')")
    }

    /// After a native write, the page reads its lists again so the screens that stay web are not stale.
    func refreshPage() {
        ShellModel.shared.runPage("window.__nativeShell && window.__nativeShell.data('refresh')")
    }

    /// A native write happened: the page and the native screens read again.
    func dataChanged() {
        refreshPage()
        NotificationCenter.default.post(name: .nahjDataChanged, object: nil)
    }
}

// MARK: - Dates a person reads

enum NDates {
    static func parse(_ iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }
    /// «منذ ساعتين» / «2 hours ago» for an ISO date; the server's own display strings («اليوم، 10:28 ص») are shown as they are.
    static func relative(_ iso: String?, arabic: Bool) -> String? {
        guard let iso, !iso.isEmpty else { return nil }
        guard let date = parse(iso) else { return iso }
        let f = RelativeDateTimeFormatter()
        f.locale = KitConfig.locale(english: !arabic)
        f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }
}
