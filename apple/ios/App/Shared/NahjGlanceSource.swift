import Foundation

extension GlanceSource where Reading == NahjGlance {
    /// The app and its widgets open the same drawer of the shared keychain group.
    static var nahj: GlanceSource<NahjGlance> {
        GlanceSource(vault: GlanceVault(service: NahjShared.service, accessGroup: NahjShared.accessGroup),
                     baseURL: URL(string: "https://nahj-os.web.app")!, path: "/api/widget")
    }

    /// `refresh`, and a refused key also drops the app's briefing: otherwise its old numbers would come back.
    func renew() async -> GlanceAnswer<NahjGlance>? {
        let answer = await refresh()
        if answer == .refused { NahjShared.clear() }
        return answer
    }
}
