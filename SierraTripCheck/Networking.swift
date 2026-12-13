import Foundation
import Security

enum HTTPError: LocalizedError {
    case status(Int, String)
    var errorDescription: String? {
        switch self {
        case .status(let code, let host): return "HTTP \(code) from \(host)"
        }
    }
}

enum HTTP {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    static func data(_ url: URL, accept: String = "application/json") async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("SierraTripCheck/1.0 (personal trip planner)", forHTTPHeaderField: "User-Agent")
        req.setValue(accept, forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw HTTPError.status(http.statusCode, url.host ?? "server")
        }
        return data
    }

    static func json<T: Decodable>(_ url: URL, accept: String = "application/json") async throws -> T {
        let d = try await data(url, accept: accept)
        return try JSONDecoder().decode(T.self, from: d)
    }
}

/// Caltrans feeds encode everything as strings, but be lenient in case a number or bool shows up.
struct FlexString: Decodable, Hashable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(d) }
        else if let b = try? c.decode(Bool.self) { value = b ? "true" : "false" }
        else { value = "" }
    }
}

enum DateParsing {
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func iso(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return plain.date(from: s) ?? fractional.date(from: s)
    }

    /// Parses NWS `validTime` strings such as "2026-12-27T06:00:00+00:00/PT6H" or ".../P1DT6H".
    static func interval(_ s: String) -> (start: Date, end: Date, duration: TimeInterval)? {
        let parts = s.split(separator: "/")
        guard parts.count == 2, let start = iso(String(parts[0])) else { return nil }
        let d = String(parts[1])
        guard let re = try? NSRegularExpression(pattern: #"^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?$"#),
              let m = re.firstMatch(in: d, range: NSRange(d.startIndex..., in: d)) else { return nil }
        func num(_ i: Int) -> Double {
            let r = m.range(at: i)
            guard r.location != NSNotFound, let rr = Range(r, in: d) else { return 0 }
            return Double(d[rr]) ?? 0
        }
        let seconds = (num(1) * 24 * 60 + num(2) * 60 + num(3)) * 60
        guard seconds > 0 else { return nil }
        return (start, start.addingTimeInterval(seconds), seconds)
    }
}

enum Fmt {
    static let pacific = TimeZone(identifier: "America/Los_Angeles")!

    private static let local: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = pacific
        f.dateFormat = "EEE MMM d, h:mm a"
        return f
    }()

    static func when(_ d: Date) -> String { local.string(from: d) }

    static func route(_ r: String) -> String {
        switch r {
        case "395": return "US-395"
        case "50": return "US-50"
        case "80": return "I-80"
        case "190": return "CA-190"
        default: return "Route \(r)"
        }
    }
}

// MARK: - Keychain (for the optional Nevada 511 developer key)

enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "SierraTripCheck",
         kSecAttrAccount as String: key]
    }

    static func get(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for key: String) {
        SecItemDelete(query(key) as CFDictionary)
        guard !value.isEmpty else { return }
        var q = query(key)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}
