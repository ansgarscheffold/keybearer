import Foundation
import CryptoKit
import CommonCrypto
import Security

enum VaultError: LocalizedError {
    case wrongPassword
    case corrupted
    case keyDerivation
    case database(String)
    case keychain(OSStatus)
    case notUnlocked

    var errorDescription: String? {
        switch self {
        case .wrongPassword: t("Falsches Passwort.")
        case .corrupted: t("Die Tresor-Datei ist beschädigt oder unbekannt.")
        case .keyDerivation: t("Schlüssel konnte nicht abgeleitet werden.")
        case .database(let msg): t("Datenbankfehler: %@", msg)
        case .keychain(let status): t("Schlüsselbund-Fehler (%@).", "\(status)")
        case .notUnlocked: t("Der Tresor ist gesperrt.")
        }
    }
}

/// File header: "KYDN" | version (1 byte) | salt (16 bytes) | PBKDF2 iterations (UInt32 BE).
/// The header is authenticated as AAD, so it cannot be tampered with.
struct VaultHeader {
    static let magic = Data("KYDN".utf8)
    static let version: UInt8 = 1
    static let length = 4 + 1 + 16 + 4

    var salt: Data
    var iterations: UInt32

    var encoded: Data {
        var d = Self.magic
        d.append(Self.version)
        d.append(salt)
        withUnsafeBytes(of: iterations.bigEndian) { d.append(contentsOf: $0) }
        return d
    }

    init(salt: Data, iterations: UInt32) {
        self.salt = salt
        self.iterations = iterations
    }

    init(parsing file: Data) throws {
        let bytes = [UInt8](file.prefix(Self.length))
        guard bytes.count == Self.length,
              Data(bytes[0..<4]) == Self.magic,
              bytes[4] == Self.version else { throw VaultError.corrupted }
        salt = Data(bytes[5..<21])
        iterations = bytes[21..<25].reduce(0) { ($0 << 8) | UInt32($1) }
        guard (100_000...50_000_000).contains(iterations) else { throw VaultError.corrupted }
    }
}

enum VaultCrypto {
    static let defaultIterations: UInt32 = 1_000_000

    static func randomSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    /// PBKDF2-HMAC-SHA256 → 256-bit key.
    static func deriveKey(password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        let pw = Array(password.precomposedStringWithCanonicalMapping.utf8)
        guard !pw.isEmpty else { throw VaultError.wrongPassword }
        var out = [UInt8](repeating: 0, count: 32)
        let status = pw.withUnsafeBufferPointer { pwPtr in
            salt.withUnsafeBytes { saltPtr in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    UnsafeRawPointer(pwPtr.baseAddress!).assumingMemoryBound(to: CChar.self), pw.count,
                    saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations,
                    &out, out.count)
            }
        }
        guard status == kCCSuccess else { throw VaultError.keyDerivation }
        defer { _ = out.withUnsafeMutableBytes { memset_s($0.baseAddress, 32, 0, 32) } }
        return SymmetricKey(data: out)
    }

    /// AES-256-GCM, header bound as associated data.
    static func seal(_ plain: Data, key: SymmetricKey, header: VaultHeader) throws -> Data {
        let aad = header.encoded
        let box = try AES.GCM.seal(plain, using: key, authenticating: aad)
        guard let combined = box.combined else { throw VaultError.corrupted }
        return aad + combined
    }

    static func open(_ file: Data, key: SymmetricKey) throws -> Data {
        let header = try VaultHeader(parsing: file)
        let box: AES.GCM.SealedBox
        do { box = try AES.GCM.SealedBox(combined: Data(file.dropFirst(VaultHeader.length))) }
        catch { throw VaultError.corrupted }
        do { return try AES.GCM.open(box, using: key, authenticating: header.encoded) }
        catch { throw VaultError.wrongPassword }
    }
}

enum VaultStore {
    /// `KEYBEARER_DEMO=1` uses a separate, throwaway vault (for screenshots); the real vault is never touched.
    static let isDemo = ProcessInfo.processInfo.environment["KEYBEARER_DEMO"] == "1"
    /// Set by the unit tests; like the demo vault it keeps the real vault and keychain item out of reach.
    nonisolated(unsafe) static var testDirectory: URL?
    static var isSandbox: Bool { isDemo || testDirectory != nil }
    static var directory: URL {
        if let testDirectory { return testDirectory }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(isDemo ? "Keybearer-Demo" : "Keybearer", isDirectory: true)
    }
    static var fileURL: URL { directory.appendingPathComponent("vault.keybearer") }
    static var backupURL: URL { directory.appendingPathComponent("vault.keybearer.bak") }

    /// Files that could not be opened are kept under this name before the backup takes over.
    static var damagedURL: URL { directory.appendingPathComponent("vault.keybearer.damaged") }

    /// True as well when only the backup is left: it can still be unlocked.
    static var exists: Bool {
        [fileURL, backupURL].contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func read() throws -> Data { try Data(contentsOf: fileURL) }

    /// Makes the backup the current vault again; the damaged file is set aside, not deleted.
    static func restoreBackup(_ backup: Data) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            try? fm.removeItem(at: damagedURL)
            try fm.moveItem(at: fileURL, to: damagedURL)
        }
        try write(backup)
    }

    static func write(_ data: Data) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        if fm.fileExists(atPath: fileURL.path) {
            try? fm.removeItem(at: backupURL)
            try? fm.copyItem(at: fileURL, to: backupURL)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
        }
        try data.write(to: fileURL, options: [.atomic])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

extension SymmetricKey {
    var rawData: Data { withUnsafeBytes { Data($0) } }
}
