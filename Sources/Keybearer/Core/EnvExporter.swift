import Foundation

/// Writes entries as `.env` text, the counterpart to `EnvImporter`.
enum EnvExporter {
    /// Entries that can be written: a variable name plus a value.
    static func exportable(_ entries: [Entry]) -> [Entry] {
        entries.filter { $0.primarySecret != nil && !$0.envName.contains(where: { $0.isWhitespace || $0 == "=" }) && !$0.envName.isEmpty }
    }

    static func render(_ entries: [Entry]) -> String {
        exportable(entries).map { e in
            let title = e.title.split(whereSeparator: \.isNewline).joined(separator: " ")
            return "# \(title)\n\(e.envName)=\(quote(e.primarySecret?.value ?? ""))"
        }
        .joined(separator: "\n\n") + "\n"
    }

    /// Variable names used by more than one of the entries: in a .env only the last one would count.
    static func duplicateNames(_ entries: [Entry]) -> [String] {
        Dictionary(grouping: entries, by: \.envName).filter { $0.value.count > 1 }.keys.sorted()
    }

    /// Quoting that both dotenv libraries and `source .env` read back unchanged.
    static func quote(_ v: String) -> String {
        if v.range(of: #"^[A-Za-z0-9_@%+=:,./\-]+$"#, options: .regularExpression) == v.startIndex..<v.endIndex { return v }
        if !v.contains("'"), !v.contains("\n") { return "'\(v)'" }
        let escaped = v.reduce(into: "") { out, c in
            if "\\\"$`".contains(c) { out.append("\\") }
            out.append(c)
        }
        return "\"\(escaped)\""
    }
}
