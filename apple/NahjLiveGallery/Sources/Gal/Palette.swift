import SwiftUI
/// The app's own colours (apple/ios/App/Shared/NahjShared.swift `NahjPalette`), repeated here so the gallery builds without the app's other files.
enum NahjPalette {
    static let accent = Color(red: 47 / 255, green: 107 / 255, blue: 85 / 255)
    static let deep = Color(red: 19 / 255, green: 32 / 255, blue: 28 / 255)
    static let tint = Color(red: 207 / 255, green: 232 / 255, blue: 220 / 255)
    static let amber = Color(red: 236 / 255, green: 192 / 255, blue: 126 / 255)
    static let rose = Color(red: 243 / 255, green: 167 / 255, blue: 156 / 255)

    static var field: LinearGradient {
        LinearGradient(colors: [accent, deep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
