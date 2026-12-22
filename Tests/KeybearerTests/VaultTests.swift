import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Keybearer

/// Vault lifecycle against a throwaway directory. Serialized because the directory is global.
@MainActor @Suite(.serialized) final class VaultTests {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keybearer-tests-\(UUID().uuidString)")
    private let password = "correct horse"

    init() {
        VaultStore.testDirectory = dir
        _ = NSApplication.shared
    }
    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }

    private func entry(_ title: String, _ value: String = "secret-value-123") -> Entry {
        var e = Entry.new(.apiKey); e.title = title; e.fields[0].value = value
        return e
    }

    private func newVault() async throws -> (AppState, () -> Int) {
        let state = AppState()
        #expect(state.phase == .onboarding)
        final class Box { var n = 0 }
        let box = Box()
        state.onSaveError = { _ in box.n += 1 }
        try await state.createVault(password: password, enableQuickUnlock: false)
        return (state, { box.n })
    }

    @Test func roundTripIncludingExpiryAndUnicode() async throws {
        let (state, _) = try await newVault()
        var e = entry("Schlüssel 🔑", "a\"b\\c\nd")
        e.expires = Date(timeIntervalSince1970: 1_900_000_000); e.notes = "Zeile 1\nZeile 2"; e.favorite = true
        #expect(state.save(e))
        state.lock()
        #expect(state.entries.isEmpty && state.phase == .locked)
        await #expect(throws: VaultError.self) { try await state.unlock(password: "wrong password") }
        try await state.unlock(password: password)
        let got = try #require(state.entries.first)
        #expect(got.title == e.title && got.fields == e.fields && got.expires == e.expires && got.notes == e.notes && got.favorite)
        let raw = try Data(contentsOf: VaultStore.fileURL)
        #expect(raw.range(of: Data("Zeile 1".utf8)) == nil, "nothing readable on disk")
        let mode = try FileManager.default.attributesOfItem(atPath: VaultStore.fileURL.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func blankNameFallsBackToTheService() async throws {
        let (state, _) = try await newVault()
        func key(_ title: String, _ service: String?, _ value: String = "secret-value-123", typed: String = "") -> Entry {
            var e = entry(title, value); e.serviceID = service; e.subtitle = ServiceCatalog.service(service)?.name ?? typed
            return e
        }
        let first = state.titled(key("  ", "openai"))
        #expect(first.title == "OpenAI")
        #expect(state.save(first))
        #expect(state.titled(key("", "openai")).title == "OpenAI 2")
        #expect(state.titled(key("Privat", "openai")).title == "Privat", "typed names stay")
        #expect(state.titled(key("", "stripe", "sk_test_51Hq8mN2")).title == "Stripe (\(t("Test")))")
        #expect(state.titled(key("", "stripe", "sk_live_51Hq8mN2")).title == "Stripe")
        #expect(state.titled(key("", nil, typed: "Meine App")).title == "Meine App")
        #expect(state.titled(key("", nil)).title.isEmpty, "nothing to derive a name from")
        // Clearing the name of a stored entry must not collide with the entry itself.
        var again = first; again.title = ""
        #expect(state.titled(again).title == "OpenAI")
        var server = Entry.new(.server); server.fields[0].value = "host.dev"
        #expect(state.titled(server).title == "host.dev")
    }

    @Test func secondLineNeverRepeatsTheName() {
        var e = entry("openai "); e.serviceID = "openai"; e.subtitle = "OpenAI"
        #expect(e.rowSubtitle == "openai.com" && e.distinctSubtitle == nil)
        #expect(e.matches("openai.com"))
        e.title = "OpenAI – Privat"
        #expect(e.rowSubtitle == "OpenAI")
        var custom = entry("Meine App"); custom.subtitle = "Meine App"; custom.envName = "MY_KEY"
        #expect(custom.rowSubtitle == "MY_KEY")
        custom.envName = ""
        #expect(custom.rowSubtitle == EntryKind.apiKey.title)
    }

    @Test func failedSaveIsReportedAndRolledBack() async throws {
        let (state, errors) = try await newVault()
        #expect(state.save(entry("First")))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        #expect(!state.save(entry("Second")))
        state.importEntries([entry("Third")])
        #expect(errors() == 2)
        #expect(state.toast?.contains("1") != true, "no success message")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        #expect(state.save(entry("Fourth")))
        #expect(state.entries.map(\.title) == ["First", "Fourth"], "failed changes must not sneak in later")
    }

    @Test func changePassword() async throws {
        let (state, _) = try await newVault()
        state.save(entry("A"))
        await #expect(throws: VaultError.self) { try await state.changePassword(current: "nope", new: "new password") }

        // Disk not writable → the old password stays valid everywhere.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        await #expect(throws: (any Error).self) { try await state.changePassword(current: self.password, new: "new password") }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        state.save(entry("B"))
        state.lock()
        try await state.unlock(password: password)
        #expect(state.entries.count == 2)

        try await state.changePassword(current: password, new: "new password")
        #expect(!FileManager.default.fileExists(atPath: VaultStore.backupURL.path))
        state.lock()
        await #expect(throws: VaultError.self) { try await state.unlock(password: self.password) }
        try await state.unlock(password: "new password")
        #expect(state.entries.count == 2)
    }

    @Test(arguments: ["body", "header", "missing"])
    func damagedVaultFallsBackToBackup(_ kind: String) async throws {
        let (state, _) = try await newVault()
        state.save(entry("Old")); state.save(entry("New"))
        state.lock()
        var data = try Data(contentsOf: VaultStore.fileURL)
        switch kind {
        case "body": data[data.count - 40] ^= 0xFF; try data.write(to: VaultStore.fileURL)
        case "header": try Data("garbage".utf8).write(to: VaultStore.fileURL)
        default: try FileManager.default.removeItem(at: VaultStore.fileURL)
        }
        let fresh = AppState()
        #expect(fresh.phase == .locked, "must not offer to create a new vault over the backup")
        await #expect(throws: (any Error).self) { try await fresh.unlock(password: "wrong password") }
        try await fresh.unlock(password: password)
        #expect(fresh.entries.map(\.title) == ["Old"])
        #expect(FileManager.default.fileExists(atPath: VaultStore.damagedURL.path) == (kind != "missing"))
    }

    @Test func encryptedBackupMovesToANewMac() async throws {
        let (state, _) = try await newVault()
        state.save(entry("A")); state.save(entry("B"))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).keybearer")
        defer { try? FileManager.default.removeItem(at: url) }
        try state.writeBackup(to: url)
        let data = try Data(contentsOf: url)

        // Merge: only what is missing comes back.
        state.delete(try #require(state.entries.first { $0.title == "A" }))
        try await state.changePassword(current: password, new: "another password")
        await #expect(throws: VaultError.self) { try await state.mergeBackup(data, password: "another password") }
        try await state.mergeBackup(data, password: password)
        #expect(state.entries.map(\.title) == ["A", "B"])

        // New Mac: adopt it as the vault.
        state.resetVault()
        #expect(state.phase == .onboarding && !VaultStore.exists)
        #expect(throws: VaultError.self) { try state.adoptBackup(Data("junk".utf8)) }
        try state.adoptBackup(data)
        #expect(state.phase == .locked)
        try await state.unlock(password: password)
        #expect(state.entries.count == 2)
    }

    @Test func opensVaultsFromVersion1() async throws {
        // Database without the later columns, as written by the first release.
        let old = try VaultDatabase(serialized: nil)
        try old.upsert(entry("X"))
        let reopened = try VaultDatabase(serialized: try old.serialize())
        #expect(try reopened.fetchAll().first?.expires == nil)
        // JSON exports made before the expiry date existed.
        let json = #"{"id":"7B1E7F0C-0C0B-4C55-9E3B-1C6E9E1B2A3D","kind":"apiKey","title":"T","subtitle":"","fields":[],"notes":"","favorite":false,"created":0,"updated":0,"envName":""}"#
        #expect(try JSONDecoder().decode(Entry.self, from: Data(json.utf8)).expires == nil)
    }

    @Test func lockClearsEverything() async throws {
        let (state, _) = try await newVault()
        state.save(entry("A"))
        state.pendingDelete = state.entries[0]; state.duplicate(state.entries[0])
        #expect(state.editing?.title == "A 2" && state.editing?.id != state.entries[0].id)
        state.envExportOpen = true
        state.lock()
        #expect(state.pendingDelete == nil && state.editing == nil && !state.envExportOpen && state.selection == nil)
    }

    @Test func pastedListOpensTheImport() async throws {
        let (state, _) = try await newVault()
        state.startQuickAdd(prefill: "A_KEY=abcdefgh\nB_KEY=ijklmnop")
        #expect(state.envImportOpen && state.quickAdd == nil)
        state.envImportOpen = false
        state.startQuickAdd(prefill: "-----BEGIN PRIVATE KEY-----\nMIIabcdef123\nabcdef4567==\n-----END PRIVATE KEY-----")
        #expect(!state.envImportOpen && state.quickAdd != nil)
    }

    @Test func clipboardIsClearedOnlyIfItIsStillOurs() {
        let pb = NSPasteboard(name: .init("keybearer-test-\(UUID())"))
        Clipboard.copy("secret", clearAfter: 60, to: pb)
        #expect(pb.string(forType: .string) == "secret")
        Clipboard.clearPending(pb)
        #expect(pb.string(forType: .string) == nil)
        Clipboard.copy("secret", clearAfter: 60, to: pb)
        pb.clearContents(); pb.setString("user text", forType: .string)
        Clipboard.clearPending(pb)
        #expect(pb.string(forType: .string) == "user text")
        pb.releaseGlobally()
    }
}

@Suite struct EnvExporterTests {
    @Test func survivesParserAndShell() throws {
        let values = ["simple-1", "with space", "it's", "a$HOME`x`", "q\"uote", "back\\slash 'x' $y", "l1\nl2's \"q\" \\n", "x#y #z", "abc=="]
        let entries = values.enumerated().map { i, v in
            var e = Entry.new(.apiKey); e.title = "T\(i)\nX"; e.envName = "VAR_\(i)"; e.fields[0].value = v
            return e
        }
        let text = EnvExporter.render(entries)
        #expect(EnvImporter.parse(text).map(\.value) == values)

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).env")
        try Data(text.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", ". '\(file.path)'; " + values.indices.map { "printf '%s\\001' \"$VAR_\($0)\"" }.joined(separator: ";")]
        p.standardOutput = out
        try p.run()
        let got = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        #expect(got.split(separator: "\u{1}", omittingEmptySubsequences: false).dropLast().map(String.init) == values)
    }

    @Test func skipsEntriesWithoutVariable() {
        var a = Entry.new(.apiKey); a.fields[0].value = "v"
        #expect(EnvExporter.exportable([a]).isEmpty)
        a.envName = "A"
        #expect(EnvExporter.exportable([a]).count == 1)
        #expect(EnvExporter.duplicateNames([a, a]) == ["A"])
    }
}

@Suite struct ExpiryTests {
    @Test func states() throws {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 23, minute: 50)))
        var e = Entry.new(.apiKey)
        #expect(e.expiry(now: now, calendar: cal) == nil)
        func at(_ days: Int) -> Entry.Expiry? {
            e.expires = cal.date(byAdding: .day, value: days, to: now)
            return e.expiry(now: now, calendar: cal)
        }
        #expect(at(-1) == .expired); #expect(at(0) == .soon(days: 0)); #expect(at(1) == .soon(days: 1)) // DST change
        #expect(at(14) == .soon(days: 14)); #expect(at(15) == .valid)
    }

    @Test func sshLink() {
        var e = Entry.new(.server)
        e.fields[0].value = "host.dev"; e.fields[1].value = "2222"; e.fields[2].value = "deploy"
        #expect(e.sshURL?.absoluteString == "ssh://deploy@host.dev:2222")
        e.fields[0].value = "-oProxyCommand=x"
        #expect(e.sshURL == nil && e.sshCommand == nil)
        e.fields[0].value = "a b"
        #expect(e.sshURL == nil)
    }
}
