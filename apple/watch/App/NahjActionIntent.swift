import AppIntents

// MARK: - The Action button (Apple Watch Ultra), phase 10
//
// One shortcut the person can give to the Action button (the watch's Settings, Action Button). It only opens the watch app on
// its first page, where the item that matters now is first. It changes nothing, sends nothing to the iPhone, and says nothing aloud.

struct OpenNahjTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "افتح يومي · Open my day"
    static let description = IntentDescription("يفتح تطبيق الساعة على عمل اليوم. · Opens the watch app on today's work.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult { .result() }
}

struct NahjWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenNahjTodayIntent(), phrases: ["افتح يومي في \(.applicationName)", "Open my day in \(.applicationName)"],
                    shortTitle: "يومي", systemImageName: "checklist")
    }
}
