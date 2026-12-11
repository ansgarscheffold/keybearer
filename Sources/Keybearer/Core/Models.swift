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

    var service: Service? { ServiceCatalog.service(serviceID) }

    var envExport: String? {
        guard !envName.isEmpty, let v = primarySecret?.value else { return nil }
        return "export \(envName)=\(v)"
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
        guard kind == .server, let host = value("Host") else { return nil }
        let user = value("Benutzer").map { "\($0)@" } ?? ""
        let port = value("Port").flatMap { $0 == "22" ? nil : " -p \($0)" } ?? ""
        return "ssh \(user)\(host)\(port)"
    }

    var rowSubtitle: String {
        if !subtitle.isEmpty { return subtitle }
        if kind == .server, let host = value("Host") {
            return value("Benutzer").map { "\($0)@\(host)" } ?? host
        }
        if let user = value("Benutzer") { return user }
        return kind.title
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let haystack = [title, subtitle, notes, kind.title, envName, service?.name ?? ""] + fields.filter { !$0.isSecret }.map(\.value)
        return haystack.contains { $0.localizedCaseInsensitiveContains(q) }
    }
}

enum PasswordGenerator {
    static func generate(length: Int = 24) -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789-_!@#%+=")
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return String(bytes.map { chars[Int($0) % chars.count] })
    }
}
