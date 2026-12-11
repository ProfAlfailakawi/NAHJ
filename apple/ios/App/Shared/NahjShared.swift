import Foundation
import Security
import SwiftUI

// MARK: - Shared between the app and its widget extension
//
// No App Group: that capability cannot be registered through the App Store Connect API. The app and the widget
// extension share one keychain access group instead; its `$(AppIdentifierPrefix)` form is covered by the team
// wildcard that every automatic profile already carries, so no portal registration is needed.

enum NahjShared {
    static let account = "briefing"
    static let service = "com.dralfailakawi.nahj.shared"

    /// Resolved from Info.plist (`$(AppIdentifierPrefix)` is expanded at build time). Nil in unsigned builds.
    static var accessGroup: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "NahjSharedKeychainGroup") as? String,
              !g.isEmpty, !g.contains("$(") else { return nil }
        return g
    }

    private static func query(_ item: String = account) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: item]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static func readBriefing() -> NahjBriefing? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(NahjBriefing.self, from: data)
    }

    static func writeBriefing(_ b: NahjBriefing) {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        guard let data = try? e.encode(b) else { return }
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query() as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query()
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func clear() { SecItemDelete(query() as CFDictionary) }

    // MARK: The Focus filter's choice (read by the widgets; a device setting, so it survives sign-out)

    static let focusAccount = "focus"

    static func readFocus() -> NahjFocusState {
        var q = query(focusAccount)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let state = try? JSONDecoder().decode(NahjFocusState.self, from: data) else { return .normal }
        return state
    }

    static func writeFocus(_ state: NahjFocusState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        if SecItemUpdate(query(focusAccount) as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
            var add = query(focusAccount)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    /// Before the app has written anything the widget speaks the device's language.
    static var deviceIsArabic: Bool { Locale.preferredLanguages.first?.hasPrefix("ar") ?? false }
}

/// The app's own colours (its accent and a deeper shade of it), not new ones. White text on both is above 4.5:1.
enum NahjPalette {
    static let accent = Color(red: 47 / 255, green: 107 / 255, blue: 85 / 255)
    static let deep = Color(red: 19 / 255, green: 32 / 255, blue: 28 / 255)
    static let tint = Color(red: 207 / 255, green: 232 / 255, blue: 220 / 255)
    /// DESIGN.md's night-mode `amber-ink` (#ecc07e) and `rose-ink` (#f3a79c): high and critical on the Lock Screen.
    static let amber = Color(red: 236 / 255, green: 192 / 255, blue: 126 / 255)
    static let rose = Color(red: 243 / 255, green: 167 / 255, blue: 156 / 255)

    static var field: LinearGradient {
        LinearGradient(colors: [accent, deep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
