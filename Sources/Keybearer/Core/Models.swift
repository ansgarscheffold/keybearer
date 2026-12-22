import SwiftUI

enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case apiKey, server
    var id: String { rawValue }

    var title: String {
        switch self { case .apiKey: t("API-Key"); case .server: t("Server") }
    }
    var plural: String {
        switch self { case .apiKey: t("API-Keys"); case .server: t("Server") }
    }
    var symbol: String {
        switch self { case .apiKey: "key.horizontal.fill"; case .server: "server.rack" }
    }
    var tint: Color {
        switch self {
        case .apiKey: Color(red: 0.98, green: 0.55, blue: 0.20)
        case .server: Color(red: 0.10, green: 0.70, blue: 0.68)
        }
    }
    var subtitleLabel: String {
        switch self { case .apiKey: t("Dienst / App"); case .server: t("Beschreibung") }
    }
    var subtitlePlaceholder: String {
        switch self {
        case .apiKey: t("z. B. OpenAI, Stripe, Mapbox")
        case .server: t("z. B. Hetzner VPS, Produktion")
        }
    }
    var titlePlaceholder: String {
        switch self {
        case .apiKey: t("z. B. OpenAI – Privat")
        case .server: t("z. B. Webserver")
        }
    }

    var template: [EntryField] {
        switch self {
        case .apiKey:
            [EntryField(label: t("API-Key"), value: "", isSecret: true)]
        case .server:
            [EntryField(label: t("Host"), value: "", isSecret: false),
             EntryField(label: t("Port"), value: "22", isSecret: false),
             EntryField(label: t("Benutzer"), value: "root", isSecret: false),
             EntryField(label: t("Passwort"), value: "", isSecret: true)]
        }
    }
}

struct EntryField: Codable, Identifiable, Hashable {
    var id = UUID()
    var label: String
    var value: String
    var isSecret: Bool

    /// Template labels (stored in the language used at creation) shown in the current language.
    var displayLabel: String {
        if let en = Loc.english[label] { return Loc.shared.isEnglish ? en : label }
        if Loc.shared.isEnglish { return label }
        return Loc.english.first { $0.value == label }?.key ?? label
    }
}

struct Entry: Identifiable, Hashable, Codable {
    var id = UUID()
    var kind: EntryKind
    var title: String = ""
    var subtitle: String = ""
    var fields: [EntryField] = []
    var notes: String = ""
    var favorite = false
    var created = Date()
    var updated = Date()
    var serviceID: String? = nil
    var envName: String = ""
    var expires: Date? = nil

    var service: Service? { ServiceCatalog.service(serviceID) }

    /// Keys stored before their service was in the catalog have none: look it up by the service
    /// name typed in, the key format, the variable name and finally the title.
    var withInferredService: Entry {
        guard kind == .apiKey, serviceID == nil else { return self }
        var e = self
        e.serviceID = (ServiceCatalog.named(subtitle)
            ?? ServiceCatalog.identify(secret: primarySecret?.value ?? "", envName: envName.isEmpty ? nil : envName).service
            ?? ServiceCatalog.leading(title: title))?.id
        return e
    }

    var envExport: String? {
        guard !envName.isEmpty, let v = primarySecret?.value else { return nil }
        return "export \(envName)=\(Shell.quote(v))"
    }

    static func new(_ kind: EntryKind) -> Entry {
        Entry(kind: kind, fields: kind.template)
    }

    /// Looks a field up by any of its German/English labels.
    func value(_ key: String) -> String? {
        let aliases = [key, Loc.english[key] ?? key]
        return fields.first { f in !f.value.isEmpty && aliases.contains { $0.caseInsensitiveCompare(f.label) == .orderedSame } }?.value
    }

    var primarySecret: EntryField? { fields.first { $0.isSecret && !$0.value.isEmpty } }

    var sshCommand: String? {
        guard kind == .server, let host = value("Host"), !host.hasPrefix("-") else { return nil }
        let user = value("Benutzer").map { "\($0)@" } ?? ""
        let port = value("Port").flatMap { $0 == "22" ? nil : " -p \(Shell.quote($0))" } ?? ""
        return "ssh \(Shell.quote(user + host))\(port)"
    }

    /// `ssh://user@host:port`, opened by Terminal (or whatever app handles ssh links).
    var sshURL: URL? {
        guard kind == .server, let host = value("Host"), !host.hasPrefix("-"),
              host.range(of: #"^[A-Za-z0-9.:_\-]+$"#, options: .regularExpression) != nil else { return nil }
        var c = URLComponents()
        c.scheme = "ssh"
        c.host = host.contains(":") ? "[\(host)]" : host
        c.user = value("Benutzer")
        c.port = value("Port").flatMap(Int.init).flatMap { $0 == 22 ? nil : $0 }
        return c.url
    }

    // MARK: Expiry

    enum Expiry: Equatable { case valid, soon(days: Int), expired }

    /// Days before the expiry date from which an entry is flagged.
    static let expiryWarningDays = 14

    /// nil without an expiry date. The expiry day itself still counts as valid ("soon", 0 days).
    func expiry(now: Date = Date(), calendar: Calendar = .current) -> Expiry? {
        guard let expires else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: expires)).day ?? 0
        if days < 0 { return .expired }
        return days <= Self.expiryWarningDays ? .soon(days: days) : .valid
    }

    /// "Abgelaufen", "Läuft in 3 Tagen ab" … – only when it needs attention.
    var expiryWarning: String? {
        switch expiry() {
        case .expired: t("Abgelaufen")
        case .soon(0): t("Läuft heute ab")
        case .soon(1): t("Läuft morgen ab")
        case .soon(let days): t("Läuft in %d Tagen ab", days)
        case .valid, nil: nil
        }
    }

    /// The service or description, unless it merely repeats the title.
    var distinctSubtitle: String? {
        let s = subtitle.trimmingCharacters(in: .whitespaces)
        let same = s.caseInsensitiveCompare(title.trimmingCharacters(in: .whitespaces)) == .orderedSame
        return s.isEmpty || same ? nil : s
    }

    /// Name an entry gets when none is typed in: "Stripe", "Stripe (Test)" for test keys, the host for servers.
    /// Empty if there is nothing to derive it from.
    var derivedTitle: String {
        if kind == .server { return value("Host") ?? "" }
        let base = service?.name ?? subtitle.trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty, let env = ServiceCatalog.environment(of: primarySecret?.value ?? ""), env != t("Live") else { return base }
        return "\(base) (\(env))"
    }

    var rowSubtitle: String {
        if let distinctSubtitle { return distinctSubtitle }
        if kind == .server, let host = value("Host") {
            return value("Benutzer").map { "\($0)@\(host)" } ?? host
        }
        if let user = value("Benutzer") { return user }
        if let service { return service.domain }
        return envName.isEmpty ? kind.title : envName
    }

    func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let haystack = [title, subtitle, notes, kind.title, envName, service?.name ?? "", service?.domain ?? ""] + fields.filter { !$0.isSecret }.map(\.value)
        // Every word has to appear somewhere, in any order: "test stripe" finds "Stripe (Test)".
        return words.allSatisfy { w in haystack.contains { $0.localizedCaseInsensitiveContains(w) } }
    }
}

enum PasswordGenerator {
    private static let classes = ["ABCDEFGHJKLMNPQRSTUVWXYZ", "abcdefghijkmnopqrstuvwxyz", "23456789", "-_!@#%+="].map(Array.init)

    /// Uniform picks from the system CSPRNG; contains at least one character of every class.
    static func generate(length: Int = 24) -> String {
        let all = classes.flatMap { $0 }
        var rng = SystemRandomNumberGenerator()
        while true {
            let pw = (0..<max(length, classes.count)).map { _ in all.randomElement(using: &rng)! }
            if classes.allSatisfy({ c in pw.contains(where: c.contains) }) { return String(pw) }
        }
    }
}

enum Shell {
    /// Quotes a value for sh / zsh / bash; harmless values stay readable.
    static func quote(_ s: String) -> String {
        if s.range(of: #"^[A-Za-z0-9_@%+=:,./\-]+$"#, options: .regularExpression) == s.startIndex..<s.endIndex, !s.isEmpty { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
