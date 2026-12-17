import Foundation
import WidgetKit

/// The app's half of the widgets: a key once the signed-in page has asked for it, a fresh reading while the app is open, and
/// nothing left behind after sign-out, another account or another role. The demo never enrols.
@MainActor
final class NahjWidgetLink {
    static let shared = NahjWidgetLink()
    private var refreshedAt = Date.distantPast
    private var asked: String?
    private let deviceKey = "nahj.widget.device"

    private lazy var enrollment: GlanceEnrollment<NahjGlance> = {
        var source = GlanceSource<NahjGlance>.nahj
        let direct = source.send
        // Enrolling goes through the page, which holds the session and its CSRF token; everything else uses the widget's key.
        source.send = { request in
            guard request.url?.lastPathComponent == "enroll" else { return await direct(request) }
            guard let body = request.httpBody.flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: String] else { return nil }
            return await NahjWidgetLink.shared.ask(body)
        }
        return GlanceEnrollment(source: source, prefix: "nahj")
    }()

    private func ask(_ body: [String: String]) async -> (Int, Data)? {
        do { try await NahjNative.shared.api.sendIgnoringBody("POST", "/api/widget/enroll", json: body); return (200, Data()) }
        catch { return nil }
    }

    private var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: deviceKey) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceKey)
        return id
    }

    /// A signed-in person as the page reports them. `force`: the app has just loaded fresh lists.
    func update(account: String?, role: String?, arabic: Bool, demo: Bool, force: Bool = false) {
        guard !demo, let account, !account.isEmpty, let role, !role.isEmpty, role != "partner" else { return }
        let who = "\(account)|\(role)"
        let now = "\(who)|\(arabic)"
        guard force || asked != now else { return }
        asked = now
        var proof = ["deviceId": deviceID, "language": arabic ? "ar" : "en"]
        if let device = GlanceSilent.deviceToken { proof["device"] = device }
        Task {
            _ = await enrollment.enroll(owner: who, proof: proof)
            _ = await refresh()
        }
    }

    /// The server's reading, at most once a minute unless a push asked for it.
    @discardableResult func refresh(force: Bool = false) async -> Bool {
        guard force || Date().timeIntervalSince(refreshedAt) > 60 else { return false }
        refreshedAt = Date()
        switch await GlanceSource<NahjGlance>.nahj.renew() {
        // `.same` too: the widgets' copy of the reading just became current again.
        case .reading?, .same?, .empty?: WidgetCenter.shared.reloadAllTimelines(); return true
        case .refused?: asked = nil; WidgetCenter.shared.reloadAllTimelines(); return false
        default: return false
        }
    }

    /// Nothing of the last person stays: the reading goes at once, then the key is withdrawn (told to the server until it answers).
    func signedOut() {
        refreshedAt = .distantPast
        asked = nil
        GlanceSource<NahjGlance>.nahj.vault.set(.reading, nil)
        Task { await enrollment.withdraw(); WidgetCenter.shared.reloadAllTimelines() }
    }
}
