import Foundation

// MARK: - Shortcuts, Siri, the approvals widget and the Focus filter: the pure rules
//
// Shared by the app, the widget extension and the unit tests (Foundation only). The rule that governs all of it:
// an approval is never decided from outside the app. A shortcut, a widget button or a Spotlight result can only
// OPEN the approval sheet, where the evidence, the risk and the reason field are; the decision is made there.

/// The sections a shortcut can open: the same ids the page publishes for its dock. The person's role decides which
/// of them exist (the app only opens one that the signed-in dock really has).
enum NahjSection: String, CaseIterable, Codable, Sendable {
    case today, learn, work, skills, practice, control, audit, analytics, connections, people, sectors

    func title(arabic: Bool) -> String {
        switch self {
        case .today: return arabic ? "اليوم" : "Today"
        case .learn: return arabic ? "يتعلّم" : "Learn"
        case .work: return arabic ? "العمل" : "Work"
        case .skills: return arabic ? "المهارات" : "Skills"
        case .practice: return arabic ? "التدريب" : "Practice"
        case .control: return arabic ? "التحكم" : "Control"
        case .audit: return arabic ? "السجل" : "Audit"
        case .analytics: return arabic ? "التحليلات" : "Analytics"
        case .connections: return arabic ? "الاتصالات" : "Connections"
        case .people: return arabic ? "الفريق" : "People"
        case .sectors: return arabic ? "القطاعات" : "Sectors"
        }
    }

    /// The section actually opened: the one asked for when the dock has it, else «اليوم» (every role has it), else nothing.
    func resolved(among dock: [String]) -> String? {
        if dock.contains(rawValue) { return rawValue }
        return dock.contains(NahjSection.today.rawValue) ? NahjSection.today.rawValue : dock.first
    }
}

/// `nahj://open/approval:<id>`: what the widget's «افتح» buttons and the review shortcut open (the approval sheet).
enum NahjApprovalLink {
    static let prefix = "approval:"
    static func destination(_ id: String) -> String { prefix + id }
    /// The approval id a destination names, or nil (the app cleans it again before using it).
    static func approvalID(fromDestination destination: String) -> String? {
        guard destination.hasPrefix(prefix) else { return nil }
        let id = String(destination.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }
}

/// The approvals widget shows a few rows at a time; its buttons flip the pages.
enum NahjApprovalsPage {
    static func pages(count: Int, perPage: Int) -> Int { perPage > 0 && count > 0 ? (count + perPage - 1) / perPage : 0 }

    /// The page after a step, wrapping both ways (0 when there is nothing to show).
    static func step(_ current: Int, by step: Int, count: Int, perPage: Int) -> Int {
        let n = pages(count: count, perPage: perPage)
        guard n > 0 else { return 0 }
        return ((current + step) % n + n) % n
    }

    static func slice<T>(_ items: [T], page: Int, perPage: Int) -> [T] {
        let n = pages(count: items.count, perPage: perPage)
        guard n > 0 else { return [] }
        let p = min(max(page, 0), n - 1)
        return Array(items[(p * perPage)..<min(items.count, (p + 1) * perPage)])
    }
}

/// What the person chose for the current Focus (Settings ▸ Focus ▸ Focus filters ▸ نهج).
struct NahjFocusState: Codable, Equatable {
    /// Approvals on the Lock Screen (Live Activity) and in the approvals widget during this Focus.
    var showApprovals: Bool
    static let normal = NahjFocusState(showApprovals: true)
}

/// Words the widget and the Siri card share (Latin digits in both languages).
enum NahjApprovalWords {
    static func waiting(_ n: Int, arabic: Bool) -> String {
        if arabic {
            switch n {
            case 0: return "لا طلبات تنتظرك"
            case 1: return "طلب واحد ينتظرك"
            case 2: return "طلبان ينتظرانك"
            case 3...10: return "\(n) طلبات تنتظرك"
            default: return "\(n) طلبًا ينتظرك"
            }
        }
        return n == 0 ? "Nothing waits for you" : n == 1 ? "1 request needs you" : "\(n) requests need you"
    }

    static func risk(_ r: Int, arabic: Bool) -> String {
        switch r {
        case 3: return arabic ? "حرجة" : "Critical"
        case 2: return arabic ? "عالية" : "High"
        case 1: return arabic ? "متوسطة" : "Medium"
        default: return arabic ? "منخفضة" : "Low"
        }
    }

    /// A row's label: the kind of action, or a plain «طلب اعتماد» when the server sent none.
    static func kind(_ ref: NahjApprovalRef, arabic: Bool) -> String {
        ref.kind.isEmpty ? (arabic ? "طلب اعتماد" : "Approval request") : ref.kind
    }

    /// «منذ 3 س» / «3h ago»: whole minutes, hours or days.
    static func age(since: Date?, now: Date, arabic: Bool) -> String? {
        guard let since, since <= now else { return nil }
        let m = Int(now.timeIntervalSince(since) / 60)
        if m < 1 { return arabic ? "الآن" : "now" }
        if m < 60 { return arabic ? "منذ \(m) د" : "\(m)m ago" }
        if m < 1440 { return arabic ? "منذ \(m / 60) س" : "\(m / 60)h ago" }
        return arabic ? "منذ \(m / 1440) ي" : "\(m / 1440)d ago"
    }
}

// MARK: - Universal Links (https://nahj-os.web.app)

/// A shared link to NAHJ opens the app instead of Safari (apple-app-site-association: server/appLinks.ts).
/// Only the shapes the site file lists are accepted: the workspace (`/app`, `/app/…`) and one approval request
/// (`/#approval=<id>`). An approval link opens the request's own sheet; the decision is still made there.
enum NahjWebLink {
    static let host = "nahj-os.web.app"

    enum Target: Equatable {
        case approval(String)
        case section(NahjSection)
        case workspace
    }

    static func target(for url: URL?) -> Target? {
        guard let url, url.scheme == "https", url.host?.lowercased() == host,
              url.port == nil, url.user == nil, url.password == nil,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = parts.percentEncodedPath
        let fragment = (parts.fragment ?? "").trimmingCharacters(in: .whitespaces)
        let workspace = path == "/app" || path == "/app/" || path.hasPrefix("/app/")
        guard workspace || path == "/" || path.isEmpty else { return nil }
        if fragment.hasPrefix("approval=") {
            let id = String(fragment.dropFirst("approval=".count))
            guard !id.isEmpty, id.count <= 128,
                  id.unicodeScalars.allSatisfy({ ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || $0 == "_" || $0 == "-" }) else { return nil }
            return .approval(id)
        }
        guard workspace else { return nil }
        if let section = NahjSection(rawValue: fragment) { return .section(section) }
        return .workspace
    }
}

// MARK: - Reopening the last page at launch

/// The app reopens the page the person was on. Never a page that is not one: an API reply, the deploy's
/// «updating» page, a demo entry link (it would start a new demo each launch) or a file.
enum NahjRestore {
    static func allowed(path: String) -> Bool {
        guard path.hasPrefix("/"), path != "/" else { return false }
        if ["/api", "/try", "/.well-known"].contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return false }
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        return !last.contains(".")   // a file: updating.html, a download, an icon
    }
}
