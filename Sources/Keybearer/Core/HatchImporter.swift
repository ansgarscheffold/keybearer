import Foundation
import CryptoKit
import CommonCrypto

/// Reads server profiles exported from Hatch ("Server exportieren" → hatch-servers.hatchservers.json).
/// Supports the plain JSON export and the passphrase-protected envelope (PBKDF2-SHA256 + AES-GCM).
enum HatchImporter {
    struct Server: Decodable {
        var name: String
        var host: String
        var port: Int
        var username: String
        var usePassword: Bool?
        var keyName: String?
        var password: String?
        var defaultPath: String?
    }

    private struct Document: Decodable { var version: Int; var servers: [Server] }
    private struct Envelope: Decodable {
        var version: Int; var kdf: String; var iterations: Int; var salt: String; var ciphertext: String
    }

    enum ImportError: LocalizedError {
        case wrongPassphrase, unsupported
        var errorDescription: String? {
            switch self {
            case .wrongPassphrase: t("Falsches Export-Passwort.")
            case .unsupported: t("Keine gültige Hatch-Exportdatei.")
            }
        }
    }

    static func isEncrypted(_ data: Data) -> Bool {
        (try? JSONDecoder().decode(Envelope.self, from: data)) != nil
    }

    static func parse(_ data: Data, passphrase: String? = nil) throws -> [Server] {
        var payload = data
        if let env = try? JSONDecoder().decode(Envelope.self, from: data) {
            guard let passphrase, let salt = Data(base64Encoded: env.salt),
                  let cipher = Data(base64Encoded: env.ciphertext),
                  let box = try? AES.GCM.SealedBox(combined: cipher) else { throw ImportError.wrongPassphrase }
            // Bounds: a damaged file must neither crash (negative / huge) nor hang the app.
            guard (1...20_000_000).contains(env.iterations) else { throw ImportError.unsupported }
            let key = derive(passphrase, salt: salt, rounds: UInt32(env.iterations))
            guard let plain = try? AES.GCM.open(box, using: key) else { throw ImportError.wrongPassphrase }
            payload = plain
        }
        guard let doc = try? JSONDecoder().decode(Document.self, from: payload) else { throw ImportError.unsupported }
        return doc.servers
    }

    /// Converts Hatch servers to Keybearer entries, skipping ones already stored (same host, port, user).
    static func entries(from servers: [Server], existing: [Entry]) -> (new: [Entry], skipped: Int) {
        func fingerprint(_ host: String, _ port: String, _ user: String) -> String {
            "\(host.lowercased()):\(port):\(user)"
        }
        var known = Set(existing.filter { $0.kind == .server }.map {
            fingerprint($0.value("Host") ?? "", $0.value("Port") ?? "22", $0.value("Benutzer") ?? "")
        })
        var result: [Entry] = []
        var skipped = 0
        for s in servers {
            let fp = fingerprint(s.host, String(s.port), s.username)
            guard !known.contains(fp) else { skipped += 1; continue }
            known.insert(fp)
            var e = Entry.new(.server)
            e.title = s.name.isEmpty ? s.host : s.name
            e.subtitle = t("Aus Hatch importiert")
            e.fields = [
                EntryField(label: t("Host"), value: s.host, isSecret: false),
                EntryField(label: t("Port"), value: String(s.port), isSecret: false),
                EntryField(label: t("Benutzer"), value: s.username, isSecret: false),
                EntryField(label: t("Passwort"), value: s.password ?? "", isSecret: true),
            ]
            var notes: [String] = []
            if s.usePassword == false, let k = s.keyName { notes.append("SSH-Key: \(k)") }
            if let p = s.defaultPath, !p.isEmpty { notes.append("Pfad: \(p)") }
            e.notes = notes.joined(separator: "\n")
            result.append(e)
        }
        return (result, skipped)
    }

    private static func derive(_ passphrase: String, salt: Data, rounds: UInt32) -> SymmetricKey {
        var derived = Data(count: 32)
        let pass = Array(passphrase.utf8)
        _ = derived.withUnsafeMutableBytes { out in
            salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passphrase, pass.count,
                                     s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                                     out.bindMemory(to: UInt8.self).baseAddress, 32)
            }
        }
        return SymmetricKey(data: derived)
    }
}
