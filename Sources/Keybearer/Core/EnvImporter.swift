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
        let lines = normalized(text).components(separatedBy: "\n")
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
                var joined = raw
                var next = i
                while closingIndex(quote, in: joined) == nil, next < lines.count {
                    joined += "\n" + lines[next]
                    next += 1
                }
                if let end = closingIndex(quote, in: joined) {
                    value = String(joined[..<end])
                    i = next
                } else {
                    value = raw // never closed: keep this line only instead of swallowing the rest of the file
                }
                if quote == "\"" { value = unescape(value) }
            } else if raw == "#" || raw.hasPrefix("# ") {
                value = "" // `KEY= # comment`
            } else {
                if let hash = raw.range(of: " #") ?? raw.range(of: "\t#") { raw = String(raw[..<hash.lowerBound]) }
                value = raw.trimmingCharacters(in: .whitespaces)
            }
            result.append(Variable(name: name, value: value, line: lineNo))
        }
        return result
    }

    /// Free-text import: one key per line. Understands `NAME=value`, `NAME: value`, `Label value`
    /// and bare keys. Quotes and `#` / `//` comments are stripped. Names that are not valid
    /// variable names (e.g. "OpenAI Key") become `OPENAI_KEY`; bare keys are named after the
    /// detected service (`OPENAI_API_KEY`) or `KEY_1`, `KEY_2` …
    static func parseFreeText(_ text: String) -> [Variable] {
        let lines = normalized(text).components(separatedBy: .newlines)
        var result: [Variable] = []
        var unnamed = 0
        func unquote(_ s: String) -> String {
            var v = s.trimmingCharacters(in: .whitespaces)
            if v.count >= 2, let q = v.first, "\"'`".contains(q), v.last == q { v = String(v.dropFirst().dropLast()) }
            return v.trimmingCharacters(in: CharacterSet(charactersIn: ",;"))
        }
        for (i, raw) in lines.enumerated() {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)) }
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("//") else { continue }
            if let hash = line.range(of: " #") { line = String(line[..<hash.lowerBound]) }

            var name: String?
            var value = line
            // NAME=value or NAME: value (":" only when it is not part of "://")
            var sep: String.Index?
            for idx in line.indices {
                let c = line[idx]
                if c == "=" { sep = idx; break }
                if c == ":", !line[line.index(after: idx)...].hasPrefix("//") { sep = idx; break }
            }
            // "abc123==" is a bare base64 key, not a variable with the value "=".
            if let s = sep, line[s...].allSatisfy({ $0 == "=" }) { sep = nil }
            // Keys that contain ":" or "=" themselves (Telegram, DeepL, postgres://user:pass@…), with or without a label.
            if sep != nil, let last = line.split(separator: " ").last,
               ServiceCatalog.matchFormat(unquote(String(last))) != nil { sep = nil }
            if let sep, line.distance(from: line.startIndex, to: sep) <= 60,
               !line[..<sep].trimmingCharacters(in: .whitespaces).isEmpty {
                name = line[..<sep].trimmingCharacters(in: .whitespaces)
                value = String(line[line.index(after: sep)...])
            } else if let lastSpace = line.lastIndex(of: " ") {
                // "Label key" → the last word is the key when it looks like one.
                let last = String(line[line.index(after: lastSpace)...])
                let head = line[..<lastSpace].trimmingCharacters(in: .whitespaces)
                if !head.isEmpty, last.count >= 8 { name = head; value = last }
            }
            value = unquote(value)
            guard value.count >= 4, !(name == nil && value.contains(" ")) else { continue }
            var finalName: String
            if let n = name {
                let isIdent = n.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." || $0 == "-" }
                finalName = isIdent ? n : n.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "_")
                if finalName.isEmpty { continue }
            } else if let s = ServiceCatalog.detect(secret: value), let env = s.env.first {
                finalName = env
            } else {
                unnamed += 1
                finalName = "KEY_\(unnamed)"
            }
            result.append(Variable(name: finalName, value: value, line: i + 1))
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

    /// Drops a byte order mark and Windows line endings.
    private static func normalized(_ text: String) -> String {
        let t = text.replacingOccurrences(of: "\r\n", with: "\n")
        return t.unicodeScalars.first == "\u{FEFF}" ? String(String.UnicodeScalarView(t.unicodeScalars.dropFirst())) : t
    }

    /// Resolves the escapes of a double-quoted value in one pass; unknown ones stay as written.
    private static func unescape(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = ""
        var escaped = false
        for c in s {
            if escaped {
                switch c {
                case "n": out.append("\n")
                case "\"", "\\", "$", "`": out.append(c)
                default: out.append("\\"); out.append(c)
                }
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else {
                out.append(c)
            }
        }
        if escaped { out.append("\\") }
        return out
    }

    /// Splits a pasted `NAME=value` line. Returns nil for bare keys, including base64 ones ending in "=".
    static func assignment(_ raw: String) -> (name: String, value: String)? {
        guard let eq = raw.firstIndex(of: "="),
              raw[..<eq].range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil,
              !raw[eq...].allSatisfy({ $0 == "=" }) else { return nil }
        let value = raw[raw.index(after: eq)...].trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        return (String(raw[..<eq]), value)
    }

    /// Several keys at once (a pasted .env or a list of keys) → belongs into the import, not the single-key form.
    static func looksLikeKeyList(_ text: String) -> Bool {
        guard text.contains("\n") else { return false }
        if parse(text).count >= 2 { return true }
        guard !text.contains("-----BEGIN") else { return false }
        return parseFreeText(text).filter { ServiceCatalog.hasKnownFormat($0.value) }.count >= 2
    }

    // MARK: Classification

    private static let secretWords = ["KEY", "TOKEN", "SECRET", "PASSWORD", "PASSWD", "PASS", "PWD", "AUTH",
                                      "CREDENTIAL", "PRIVATE", "DSN", "WEBHOOK", "SIGNING", "SALT", "CLIENT_ID", "APP_ID", "ACCOUNT_SID"]

    /// True when the variable is probably worth storing (name or value looks like a credential).
    static func looksLikeSecret(_ v: Variable) -> Bool {
        if isPlaceholder(v.value) { return false }
        let upper = v.name.uppercased()
        if ServiceCatalog.hasKnownFormat(v.value) { return true }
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
