import SwiftUI
import AppKit

struct Service: Identifiable, Hashable {
    enum Category: String { case ai, search, pay, finance, cloud, db, dev, monitor, mail, tools, health, accounting }

    let id: String
    let name: String
    let icon: String?      // Simple Icons slug (bundled SVG)
    let color: UInt32?     // brand color
    let domain: String
    let docs: String
    let keys: String
    let prefixes: [String]
    let env: [String]
    let category: Category

    var docsURL: URL? { URL(string: docs) }
    var websiteURL: URL? { URL(string: "https://\(domain)") }
    var keysURL: URL? { keys == docs ? nil : URL(string: keys) }

    var tint: Color {
        if let color {
            return Color(red: Double((color >> 16) & 0xFF) / 255, green: Double((color >> 8) & 0xFF) / 255,
                         blue: Double(color & 0xFF) / 255)
        }
        return category.fallbackTint
    }

    /// Length of the longest of its prefixes (weak ones included) that the key starts with.
    func prefixLength(in raw: String) -> Int? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return prefixes.map { $0.hasPrefix("~") ? String($0.dropFirst()) : $0 }.filter(key.hasPrefix).map(\.count).max()
    }

    /// Very light brand colors (e.g. white logos) get a dark glyph.
    var isLightColor: Bool {
        guard let c = color else { return false }
        let r = Double((c >> 16) & 0xFF), g = Double((c >> 8) & 0xFF), b = Double(c & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.78
    }
}

extension Service.Category {
    var fallbackTint: Color {
        switch self {
        case .ai: Color(red: 0.45, green: 0.35, blue: 0.95)
        case .search: Color(red: 0.95, green: 0.45, blue: 0.15)
        case .pay: Color(red: 0.20, green: 0.55, blue: 0.95)
        case .finance: Color(red: 0.10, green: 0.65, blue: 0.40)
        case .cloud: Color(red: 0.10, green: 0.62, blue: 0.70)
        case .db: Color(red: 0.25, green: 0.60, blue: 0.35)
        case .dev: Color(red: 0.30, green: 0.32, blue: 0.40)
        case .monitor: Color(red: 0.85, green: 0.30, blue: 0.35)
        case .mail: Color(red: 0.90, green: 0.35, blue: 0.55)
        case .tools: Color(red: 0.55, green: 0.40, blue: 0.85)
        case .health: Color(red: 0.20, green: 0.65, blue: 0.45)
        case .accounting: Color(red: 0.20, green: 0.45, blue: 0.70)
        }
    }
}

enum ServiceCatalog {
    static let byID: [String: Service] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static func service(_ id: String?) -> Service? { id.flatMap { byID[$0] } }

    // MARK: Detection

    /// Prefixes shared by many providers (OpenAI-style `sk-`, generic `key_`, `live_` …).
    /// They never assign a service on their own, only suggest one.
    private static let genericPrefixes: Set<String> = [
        "sk-", "key_", "live_", "test_", "sandbox_", "access_", "ak-", "as-", "fc-", "pa-", "aqe", "eaaa", "bsa", "pk", "ak",
    ]

    /// `~` marks prefixes that the catalog itself calls weak (e.g. shared by several services).
    private static func isGeneric(_ prefix: String) -> Bool {
        prefix.hasPrefix("~") || genericPrefixes.contains(prefix.lowercased())
            || (prefix.count < 4 && prefix.allSatisfy { $0.isLetter || $0.isNumber })
    }

    /// Provider-specific prefixes (`sk-ant-`, `ghp_`, `gsk_` …): safe to assign automatically.
    private static let prefixTable: [(prefix: String, service: Service)] = all
        .flatMap { s in s.prefixes.filter { !isGeneric($0) }.map { ($0, s) } }
        .sorted { $0.0.count > $1.0.count }

    /// Generic prefixes: only a hint.
    private static let weakTable: [(prefix: String, service: Service)] = all
        .flatMap { s in s.prefixes.filter { isGeneric($0) }.map { (String($0.hasPrefix("~") ? $0.dropFirst() : Substring($0)), s) } }
        .sorted { $0.0.count > $1.0.count }

    /// Unambiguous match from a provider-specific key format or prefix.
    static func detect(secret raw: String) -> Service? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 8 else { return nil }
        return matchFormat(key) ?? prefixTable.first(where: { key.hasPrefix($0.prefix) })?.service
    }

    /// Best guess from a generic prefix (e.g. `sk-` → OpenAI). Never assign automatically.
    static func guess(secret raw: String) -> Service? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= 8 else { return nil }
        return weakTable.first(where: { key.hasPrefix($0.prefix) })?.service
    }

    /// The value has a known format (unique or generic prefix).
    static func hasKnownFormat(_ raw: String) -> Bool { detect(secret: raw) != nil || guess(secret: raw) != nil }

    /// Combines token and variable name: a provider-specific format wins, then the variable
    /// name, and only then a generic prefix as a non-confident suggestion.
    static func identify(secret: String, envName: String?) -> (service: Service?, guess: Service?) {
        if let s = detect(secret: secret) {
            // Several services share a format (`AIza…`: Google Cloud, Maps, Gemini; `sk_live_…`: Stripe, Clerk) → the name decides.
            if let n = envName, let named = detect(envName: n), let own = named.prefixLength(in: secret),
               own >= s.prefixLength(in: secret) ?? 0 { return (named, nil) }
            return (s, nil)
        }
        if let n = envName, let s = detect(envName: n) { return (s, nil) }
        return (nil, guess(secret: secret))
    }

    static func detect(envName raw: String) -> Service? {
        let name = raw.uppercased()
        if let exact = all.first(where: { $0.env.contains(name) }) { return exact }
        // Whole words only: MY_OPENAI_KEY → OpenAI, but not OPENAIRE_KEY.
        let parts = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return all.first { s in
            let candidates = Set([s.id, s.name].map { $0.uppercased().filter { $0.isLetter || $0.isNumber } })
                .filter { $0.count >= 4 }
            guard !candidates.isEmpty else { return false }
            for start in parts.indices {
                var joined = ""
                for part in parts[start...].prefix(3) {
                    joined += part
                    if candidates.contains(joined) { return true }
                }
            }
            return false
        }
    }

    /// Names a service goes by: "Moonshot AI (Kimi)" → its id, the full name, "Moonshot AI", "Kimi" and the domain.
    private static let byName: [String: Service] = {
        var out: [String: Service] = [:]
        func add(_ name: String, _ s: Service) {
            let n = name.trimmingCharacters(in: .whitespaces).lowercased()
            if !n.isEmpty, out[n] == nil { out[n] = s }
        }
        for s in all { add(s.id, s); add(s.name, s) }
        for s in all { add(s.domain, s) }
        for s in all { s.name.split(whereSeparator: { "()/".contains($0) }).forEach { add(String($0), s) } }
        return out
    }()

    /// Service with exactly this name, ignoring case.
    static func named(_ raw: String) -> Service? { byName[raw.trimmingCharacters(in: .whitespaces).lowercased()] }

    /// Service a title starts with: "OpenAI – Privat", "Google Gemini 2".
    static func leading(title: String) -> Service? {
        let words = title.split(whereSeparator: { $0.isWhitespace })
        return stride(from: min(words.count, 6), to: 0, by: -1).lazy
            .compactMap { named(words.prefix($0).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ":,-–"))) }.first
    }

    /// "Live"/"Test" hint from the key format.
    static func environment(of raw: String) -> String? {
        let k = raw.lowercased()
        if k.contains("_test_") || k.hasPrefix("test_") || k.contains("sandbox") || k.contains("_sdbx_")
            || k.contains("_sbox_") || k.contains("-test-") { return t("Test") }
        if k.contains("_live_") || k.hasPrefix("live_") || k.contains("-live-") { return t("Live") }
        if raw.hasPrefix("PK") && raw.count == 20 { return t("Paper") }  // Alpaca paper trading
        return nil
    }

    // MARK: Search

    static func search(_ raw: String, limit: Int = 6) -> [Service] {
        let q = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        func rank(_ s: Service) -> Int? {
            let name = s.name.lowercased()
            if name == q || s.id == q { return 0 }
            if name.hasPrefix(q) || s.id.hasPrefix(q) { return 1 }
            if name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) { return 2 }
            if name.contains(q) || s.domain.hasPrefix(q) { return 3 }
            return nil
        }
        return all.compactMap { s in rank(s).map { (s, $0) } }
            .sorted { ($0.1, $0.0.name.count) < ($1.1, $1.0.name.count) }
            .prefix(limit).map(\.0)
    }

    // MARK: Logos

    private static var cache: [String: NSImage] = [:]

    /// Favicons bundled with the app for services without a Simple Icons logo (see Scripts/fetch_favicons.py).
    static let bundledFavicons: [String: NSImage] = {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("ServiceFavicons"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [:] }
        var out: [String: NSImage] = [:]
        for url in files where url.pathExtension == "png" {
            if let img = NSImage(contentsOf: url) { out[url.deletingPathExtension().lastPathComponent] = img }
        }
        // Full-colour vector logos (Scripts/fetch_logos.py) take precedence over the raster favicons.
        if let vdir = Bundle.main.resourceURL?.appendingPathComponent("ServiceLogos"),
           let vfiles = try? FileManager.default.contentsOfDirectory(at: vdir, includingPropertiesForKeys: nil) {
            for url in vfiles where url.pathExtension == "svg" {
                if let img = NSImage(contentsOf: url) { out[url.deletingPathExtension().lastPathComponent] = img }
            }
        }
        return out
    }()

    static func logo(for service: Service) -> NSImage? {
        guard let slug = service.icon else { return nil }
        if let img = cache[slug] { return img }
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("ServiceIcons/\(slug).svg"),
              let img = NSImage(contentsOf: url) else { return nil }
        img.isTemplate = true
        cache[slug] = img
        return img
    }
}

/// Parses things like `ssh deploy@host -p 2222`, `root@1.2.3.4`, `user@host:2222`.
struct ServerAddress {
    var user: String?
    var host: String
    var port: String?

    init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let isURL = s.hasPrefix("ssh://")
        let hadSSH = isURL || s.hasPrefix("ssh ")
        if hadSSH { s = String(s.dropFirst(isURL ? 6 : 4)).trimmingCharacters(in: .whitespaces) }
        if isURL, s.hasSuffix("/") { s.removeLast() }
        var port: String?
        // Options may come before or after the host: `ssh -p 2222 user@host`, `user@host -p 2222`.
        if let r = s.range(of: #"(^|\s)-p\s*\d{1,5}(?=\s|$)"#, options: .regularExpression) {
            port = s[r].filter(\.isNumber)
            s.removeSubrange(r)
        }
        if let r = s.range(of: #"(^|\s)-i\s*\S+(?=\s|$)"#, options: .regularExpression) { s.removeSubrange(r) }
        s = s.trimmingCharacters(in: .whitespaces)
        guard !s.contains(" ") else { return nil }
        var user: String?
        if let at = s.firstIndex(of: "@") {
            user = String(s[..<at])
            s = String(s[s.index(after: at)...])
            // Rules out URLs with credentials such as postgres://user:pass@host.
            guard user?.range(of: #"^[A-Za-z0-9._\-]+$"#, options: .regularExpression) != nil else { return nil }
        }
        if port == nil, let colon = s.lastIndex(of: ":"), s.filter({ $0 == ":" }).count == 1,
           let p = Int(s[s.index(after: colon)...]), p > 0, p < 65536 {
            port = String(p)
            s = String(s[..<colon])
        }
        if let port, !(1...65535).contains(Int(port) ?? 0) { return nil }
        let fourNumbers = s.range(of: #"^\d{1,3}(\.\d{1,3}){3}$"#, options: .regularExpression) != nil
        let isIP = fourNumbers && s.split(separator: ".").allSatisfy { (Int($0) ?? 256) <= 255 }
        let isHost = !fourNumbers && s.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil
        // A bare word is far more likely a key than a server → require ssh, user@ or an IP.
        guard (isIP || isHost), hadSSH || user != nil || isIP else { return nil }
        self.user = user
        self.host = s
        self.port = port
    }
}
