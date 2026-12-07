import Foundation

// MARK: - The sections that read lists only (skills, practice, control, audit, impact, connections, people, sector)
//
// These native screens show what the server already answers and write nothing, except the emergency pause on the
// control screen. The shapes are large and the screens read few fields, so the answer is kept as loosely typed
// JSON (`NJSON`): a field the server adds or drops never breaks an older app, and a missing one reads as empty.
// Pure Foundation: the unit tests (apple/NativeTests) run this very file.

indirect enum NJSON: Codable, Equatable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([NJSON])
    case object([String: NJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([NJSON].self) { self = .array(a) }
        else if let o = try? c.decode([String: NJSON].self) { self = .object(o) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    subscript(key: String) -> NJSON {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }
    var array: [NJSON] { if case .array(let a) = self { return a }; return [] }
    var string: String? {
        switch self {
        case .string(let s): return s.isEmpty ? nil : s
        case .number(let d): return NNumbers.plain(d)
        default: return nil
        }
    }
    var double: Double? {
        switch self {
        case .number(let d): return d
        case .string(let s): return Double(s)
        case .object(let o): return o["value"]?.double      // a measure: { value, basis, n }
        default: return nil
        }
    }
    var int: Int? { double.flatMap { $0.isFinite ? Int($0.rounded()) : nil } }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }
    /// The sentence a person reads: the Arabic or the English field, whichever the page's language asks for.
    func text(_ key: String, _ enKey: String? = nil, arabic: Bool) -> String {
        if !arabic, let enKey, let e = self[enKey].string { return e }
        return self[key].string ?? self[enKey ?? ""].string ?? ""
    }
}

/// What a read screen asks for: one or more GETs, merged under their names.
struct NMoreRead: Equatable {
    let key: String
    let parts: [(name: String, path: String)]
    static func == (a: NMoreRead, b: NMoreRead) -> Bool { a.key == b.key }

    static let skills = NMoreRead(key: "skills", parts: [("skills", "/api/skills")])
    static let practice = NMoreRead(key: "practice", parts: [("practice", "/api/practice")])
    static let control = NMoreRead(key: "control", parts: [("governance", "/api/governance"), ("autopilot", "/api/autopilot/status")])
    static let audit = NMoreRead(key: "audit", parts: [("audit", "/api/audit")])
    static let analytics = NMoreRead(key: "analytics", parts: [("analytics", "/api/analytics")])
    static let connections = NMoreRead(key: "connections", parts: [("connections", "/api/connections")])
    static let people = NMoreRead(key: "people", parts: [("people", "/api/people/coverage")])
    static let sectors = NMoreRead(key: "sectors", parts: [("sectors", "/api/sectors")])
}

/// Words and numbers for these screens (pure, so they are tested).
enum NMore {
    static func percent(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "—" }
        return NNumbers.plain((v * 10).rounded() / 10) + "%"
    }
    /// The skill's autonomy as the page names it: L0…L6.
    static func level(_ n: Int?) -> String { "L\(max(0, min(6, n ?? 0)))" }

    static func skillStatus(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "draft": return arabic ? "مسوّدة" : "Draft"
        case "proposed": return arabic ? "مقترحة" : "Proposed"
        case "approved": return arabic ? "معتمدة" : "Approved"
        case "practicing": return arabic ? "تتدرّب" : "Practising"
        case "shadow": return arabic ? "في الظل" : "Shadow"
        case "active": return arabic ? "فعّالة" : "Active"
        case "paused": return arabic ? "موقوفة" : "Paused"
        default: return s ?? ""
        }
    }
    static func risk(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "low": return arabic ? "منخفضة" : "Low"
        case "medium": return arabic ? "متوسطة" : "Medium"
        case "high": return arabic ? "عالية" : "High"
        case "critical": return arabic ? "حرجة" : "Critical"
        default: return s ?? ""
        }
    }
    static func connectorStatus(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "healthy": return arabic ? "سليمة" : "Healthy"
        case "degraded": return arabic ? "متدهورة" : "Degraded"
        case "disconnected": return arabic ? "غير متصلة" : "Disconnected"
        default: return s ?? ""
        }
    }
    static func audit(_ s: String?, arabic: Bool) -> String {
        switch s ?? "" {
        case "success": return arabic ? "نجح" : "Success"
        case "warning": return arabic ? "تنبيه" : "Warning"
        case "intercepted": return arabic ? "اعتُرض" : "Intercepted"
        default: return s ?? ""
        }
    }

    /// The emergency pause needs a reason of 3 characters or more (the server's own rule).
    static func validReason(_ raw: String) -> Bool { raw.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 }
    static func pauseBody(reason: String) -> [String: Any] { ["reason": reason.trimmingCharacters(in: .whitespacesAndNewlines)] }
}
