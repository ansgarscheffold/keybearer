import Foundation
import SQLite3

/// SQLite database that only ever lives in memory.
/// It is loaded from / written to the encrypted vault file via sqlite3_(de)serialize,
/// so plaintext never touches the disk.
final class VaultDatabase {
    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(serialized: Data?) throws {
        guard sqlite3_open(":memory:", &db) == SQLITE_OK else { throw VaultError.database("open") }
        if let data = serialized, !data.isEmpty {
            let size = data.count
            guard let raw = sqlite3_malloc64(sqlite3_uint64(size)) else { throw VaultError.database("malloc") }
            let buf = raw.assumingMemoryBound(to: UInt8.self)
            data.copyBytes(to: buf, count: size)
            let flags = UInt32(SQLITE_DESERIALIZE_FREEONCLOSE | SQLITE_DESERIALIZE_RESIZEABLE)
            guard sqlite3_deserialize(db, "main", buf, sqlite3_int64(size), sqlite3_int64(size), flags) == SQLITE_OK
            else { throw VaultError.corrupted }
        }
        try exec("""
        CREATE TABLE IF NOT EXISTS entries (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            title TEXT NOT NULL,
            subtitle TEXT NOT NULL DEFAULT '',
            fields TEXT NOT NULL,
            notes TEXT NOT NULL DEFAULT '',
            favorite INTEGER NOT NULL DEFAULT 0,
            created REAL NOT NULL,
            updated REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT);
        INSERT OR IGNORE INTO meta (key, value) VALUES ('schema', '1');
        CREATE TABLE IF NOT EXISTS icons (service TEXT PRIMARY KEY, png BLOB NOT NULL);
        """)
        // v2: service + env var name, v3: expiry date
        for column in ["service TEXT", "env TEXT NOT NULL DEFAULT ''", "expires REAL"] {
            _ = sqlite3_exec(db, "ALTER TABLE entries ADD COLUMN \(column)", nil, nil, nil) // ignore "duplicate column"
        }
    }

    deinit { close() }

    func close() {
        if let db { sqlite3_close_v2(db) }
        db = nil
    }

    func serialize() throws -> Data {
        var size: sqlite3_int64 = 0
        guard let ptr = sqlite3_serialize(db, "main", &size, 0) else { throw VaultError.database("serialize") }
        defer { sqlite3_free(ptr) }
        return Data(bytes: ptr, count: Int(size))
    }

    private var lastError: String { String(cString: sqlite3_errmsg(db)) }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw VaultError.database(lastError) }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw VaultError.database(lastError) }
        return stmt
    }

    func fetchAll() throws -> [Entry] {
        let stmt = try prepare("SELECT id, kind, title, subtitle, fields, notes, favorite, created, updated, service, env, expires FROM entries")
        defer { sqlite3_finalize(stmt) }
        var result: [Entry] = []
        let decoder = JSONDecoder()
        while sqlite3_step(stmt) == SQLITE_ROW {
            func text(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
            guard let id = UUID(uuidString: text(0)) else { continue }
            let fields = (try? decoder.decode([EntryField].self, from: Data(text(4).utf8))) ?? []
            result.append(Entry(
                id: id,
                kind: EntryKind(rawValue: text(1)) ?? .apiKey,
                title: text(2),
                subtitle: text(3),
                fields: fields,
                notes: text(5),
                favorite: sqlite3_column_int(stmt, 6) != 0,
                created: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7)),
                updated: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8)),
                serviceID: sqlite3_column_text(stmt, 9).map { String(cString: $0) },
                envName: text(10),
                expires: sqlite3_column_type(stmt, 11) == SQLITE_NULL ? nil
                    : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 11))))
        }
        return result
    }

    func upsert(_ e: Entry) throws {
        let stmt = try prepare("""
        INSERT OR REPLACE INTO entries (id, kind, title, subtitle, fields, notes, favorite, created, updated, service, env, expires)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """)
        defer { sqlite3_finalize(stmt) }
        let fieldsJSON = String(decoding: try JSONEncoder().encode(e.fields), as: UTF8.self)
        sqlite3_bind_text(stmt, 1, e.id.uuidString, -1, Self.transient)
        sqlite3_bind_text(stmt, 2, e.kind.rawValue, -1, Self.transient)
        sqlite3_bind_text(stmt, 3, e.title, -1, Self.transient)
        sqlite3_bind_text(stmt, 4, e.subtitle, -1, Self.transient)
        sqlite3_bind_text(stmt, 5, fieldsJSON, -1, Self.transient)
        sqlite3_bind_text(stmt, 6, e.notes, -1, Self.transient)
        sqlite3_bind_int(stmt, 7, e.favorite ? 1 : 0)
        sqlite3_bind_double(stmt, 8, e.created.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 9, e.updated.timeIntervalSince1970)
        if let s = e.serviceID { sqlite3_bind_text(stmt, 10, s, -1, Self.transient) } else { sqlite3_bind_null(stmt, 10) }
        sqlite3_bind_text(stmt, 11, e.envName, -1, Self.transient)
        if let d = e.expires { sqlite3_bind_double(stmt, 12, d.timeIntervalSince1970) } else { sqlite3_bind_null(stmt, 12) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw VaultError.database(lastError) }
    }

    // MARK: Downloaded favicons (opt-in), stored encrypted with the vault

    func icons() -> [String: Data] {
        guard let stmt = try? prepare("SELECT service, png FROM icons") else { return [:] }
        defer { sqlite3_finalize(stmt) }
        var out: [String: Data] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let id = sqlite3_column_text(stmt, 0), let blob = sqlite3_column_blob(stmt, 1) else { continue }
            out[String(cString: id)] = Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 1)))
        }
        return out
    }

    func setIcon(_ png: Data, for service: String) throws {
        let stmt = try prepare("INSERT OR REPLACE INTO icons (service, png) VALUES (?, ?)")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, service, -1, Self.transient)
        _ = png.withUnsafeBytes { sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32(png.count), Self.transient) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw VaultError.database(lastError) }
    }

    func deleteAll() throws {
        let stmt = try prepare("DELETE FROM entries")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw VaultError.database(lastError) }
    }

    func delete(id: UUID) throws {
        let stmt = try prepare("DELETE FROM entries WHERE id = ?")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, id.uuidString, -1, Self.transient)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw VaultError.database(lastError) }
    }
}
