import Foundation

/// Finds `.env` files on disk and reads their variables. Fully offline: only the local
/// file system is touched, nothing is written and values stay in memory until imported.
enum EnvImporter {
    struct Variable: Hashable {
        var name: String
        var value: String
        var line: Int
    }

    struct FoundFile: Identifiable, Hashable {
        var id: URL { url }
        var url: URL
        var variables: [Variable]
    }

    // MARK: Finding files

    /// Directories that never contain a project's own .env (dependencies, caches, build output).
    static let skippedDirectories: Set<String> = [
        "node_modules", "bower_components", "vendor", "Pods", "Carthage", "DerivedData", "build", "dist", "out",
        "target", ".build", "__pycache__", "venv", "env", "site-packages", "Library", "Applications",
        "Pictures", "Music", "Movies", "Photos Library.photoslibrary",
    ]

    /// Template files that almost always hold placeholders, not real secrets.
    private static let templateSuffixes = ["example", "sample", "template", "dist", "defaults", "default", "tpl", "schema"]

    static func isEnvFile(_ name: String) -> Bool {
        let lower = name.lowercased()
        let isEnv = lower == ".env" || lower.hasPrefix(".env.") || lower.hasSuffix(".env")
        guard isEnv else { return false }
        return !templateSuffixes.contains { lower.hasSuffix(".\($0)") || lower.contains(".\($0).") }
    }

    /// Walks `root` and returns every .env file found. Hidden folders (.git, .cache, …) and
    /// dependency folders are skipped. `progress` gets the number of folders visited so far.
    static func scan(_ root: URL, progress: @Sendable (Int, String) -> Void) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                          options: [], errorHandler: { _, _ in true }) else { return [] }
        var found: [URL] = []
        var folders = 0
        while let url = walker.nextObject() as? URL {
            if Task.isCancelled { break }
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let name = url.lastPathComponent
            if v.isSymbolicLink == true { continue }
            if v.isDirectory == true {
                if name.hasPrefix(".") || v.isPackage == true || skippedDirectories.contains(name)
                    || (name == ".Trash") {
                    walker.skipDescendants()
                    continue
                }
                folders += 1
                if folders % 200 == 0 { progress(folders, url.path(percentEncoded: false)) }
                continue
            }
            if isEnvFile(name), (v.fileSize ?? 0) < 512_000 { found.append(url) }
        }
        progress(folders, "")
        return found.sorted { $0.path < $1.path }
    }

    static func read(_ url: URL) -> FoundFile? {
        guard let data = try? Data(contentsOf: url), data.count < 512_000,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        return FoundFile(url: url, variables: parse(text))
    }

    // MARK: Parsing

    /// Parses dotenv syntax: `KEY=value`, `export KEY=value`, quotes, inline comments and
    /// multi-line double-quoted values (e.g. private keys). `${VAR}` references are kept as text.
    static func parse(_ text: String) -> [Variable] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var result: [Variable] = []
        var i = 0
        while i < lines.count {
            let lineNo = i + 1
            var line = lines[i].trimmingCharacters(in: .whitespaces)
            i += 1
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let name = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." || $0 == "-" }) else { continue }
            var raw = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)

            var value: String
            if let quote = raw.first, quote == "\"" || quote == "'" || quote == "`" {
                raw.removeFirst()
                // Value may continue on following lines until the closing quote.
                while !hasClosing(quote, in: raw), i < lines.count {
                    raw += "\n" + lines[i]
                    i += 1
                }
                if let end = closingIndex(quote, in: raw) { raw = String(raw[..<end]) }
                value = raw
                if quote == "\"" {
                    value = value.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
                }
            } else {
                if let hash = raw.range(of: " #") ?? raw.range(of: "\t#") { raw = String(raw[..<hash.lowerBound]) }
                value = raw.trimmingCharacters(in: .whitespaces)
            }
            result.append(Variable(name: name, value: value, line: lineNo))
        }
        return result
    }

    private static func closingIndex(_ quote: Character, in s: String) -> String.Index? {
        var escaped = false
        for idx in s.indices {
            let c = s[idx]
            if escaped { escaped = false; continue }
            if c == "\\" && quote == "\"" { escaped = true; continue }
            if c == quote { return idx }
        }
        return nil
    }

    private static func hasClosing(_ quote: Character, in s: String) -> Bool { closingIndex(quote, in: s) != nil }

    // MARK: Classification

    private static let secretWords = ["KEY", "TOKEN", "SECRET", "PASSWORD", "PASSWD", "PASS", "PWD", "AUTH",
                                      "CREDENTIAL", "PRIVATE", "DSN", "WEBHOOK", "SIGNING", "SALT", "CLIENT_ID", "APP_ID", "ACCOUNT_SID"]

    /// True when the variable is probably worth storing (name or value looks like a credential).
    static func looksLikeSecret(_ v: Variable) -> Bool {
        if isPlaceholder(v.value) { return false }
        let upper = v.name.uppercased()
        if ServiceCatalog.detect(secret: v.value) != nil { return true }
        if secretWords.contains(where: { upper.contains($0) }) { return true }
        if upper.hasSuffix("_URL") || upper.hasSuffix("_URI"), v.value.contains("://"), v.value.contains("@") { return true } // DB URL with credentials
        return false
    }

    static func isPlaceholder(_ raw: String) -> Bool {
        let v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if v.count < 6 { return true }
        if v.hasPrefix("${") || v.hasPrefix("$") && !v.contains(" ") && v.count < 40 && v.dropFirst().allSatisfy({ $0.isLetter || $0 == "_" || $0.isNumber }) { return true }
        if v.hasPrefix("<") && v.hasSuffix(">") { return true }
        let markers = ["your_", "your-", "yourkey", "changeme", "change_me", "replace", "placeholder", "xxxxx", "todo", "insert", "example", "dummy", "..."]
        return markers.contains { v.contains($0) }
    }

    /// "OPENAI_API_KEY" → "Openai Api Key"
    static func prettify(_ name: String) -> String {
        name.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == "." })
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
    }

    /// Folder that holds the .env, used as project name ("~/Code/shop/.env" → "shop").
    static func projectName(of url: URL) -> String {
        url.deletingLastPathComponent().lastPathComponent
    }
}
