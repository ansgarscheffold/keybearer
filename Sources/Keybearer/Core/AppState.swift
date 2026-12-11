import SwiftUI
import CryptoKit
import AppKit

@MainActor
@Observable
final class AppState {
    enum Phase: Equatable { case onboarding, locked, unlocked }

    var phase: Phase {
        didSet { StatusBarController.shared.updateIcon() }
    }
    var entries: [Entry] = []
    var selection: Entry.ID?
    var editing: Entry?
    var toast: String?
    var pendingDelete: Entry?
    var quickAdd: QuickAddRequest?
    var envImportOpen = false
    var favicons: [String: NSImage] = ServiceCatalog.bundledFavicons

    var fetchFavicons: Bool = UserDefaults.standard.bool(forKey: "fetchFavicons") {
        didSet {
            UserDefaults.standard.set(fetchFavicons, forKey: "fetchFavicons")
            refreshFavicons()
        }
    }
    @ObservationIgnored private var faviconAttempts: Set<String> = []

    var showMenuBarIcon: Bool = UserDefaults.standard.object(forKey: "showMenuBarIcon") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showMenuBarIcon, forKey: "showMenuBarIcon")
            StatusBarController.shared.setVisible(showMenuBarIcon)
        }
    }

    /// Menu-bar-only mode: no Dock icon, no window at launch. Implies the menu bar icon.
    var menuBarOnly: Bool = UserDefaults.standard.bool(forKey: "menuBarOnly") {
        didSet {
            UserDefaults.standard.set(menuBarOnly, forKey: "menuBarOnly")
            if menuBarOnly { showMenuBarIcon = true }
            applyActivationPolicy()
        }
    }

    func applyActivationPolicy() {
        NSApplication.shared.setActivationPolicy(menuBarOnly ? .accessory : .regular)
        if !menuBarOnly { NSApp.activate() }
    }

    var quickUnlockEnabled = QuickUnlock.isEnabled
    var autoLockMinutes: Int = UserDefaults.standard.object(forKey: "autoLockMinutes") as? Int ?? 5 {
        didSet { UserDefaults.standard.set(autoLockMinutes, forKey: "autoLockMinutes") }
    }
    var clipboardSeconds: Int = UserDefaults.standard.object(forKey: "clipboardSeconds") as? Int ?? 30 {
        didSet { UserDefaults.standard.set(clipboardSeconds, forKey: "clipboardSeconds") }
    }

    @ObservationIgnored private var db: VaultDatabase?
    @ObservationIgnored private var key: SymmetricKey?
    @ObservationIgnored private var header: VaultHeader?
    @ObservationIgnored private var lastActivity = Date()
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var monitors: [Any] = []

    init() {
        phase = VaultStore.exists ? .locked : .onboarding
        if !VaultStore.exists, QuickUnlock.isEnabled { QuickUnlock.disable(); quickUnlockEnabled = false }
        startMonitors()
        StatusBarController.shared.install(state: self)
        if VaultStore.isDemo { Task { @MainActor in await self.runDemoScene() } }
    }

    /// Screenshot scenes for the demo vault: KEYBEARER_DEMO_SCENE = onboarding | lock | detail | quickadd | menu | envimport
    /// (envimport scans KEYBEARER_DEMO_ENV_DIR right away).
    private func runDemoScene() async {
        let env = ProcessInfo.processInfo.environment
        if env["KEYBEARER_APPEARANCE"] == "dark" { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if env["KEYBEARER_APPEARANCE"] == "light" { NSApp.appearance = NSAppearance(named: .aqua) }
        let scene = env["KEYBEARER_DEMO_SCENE"] ?? "detail"
        try? FileManager.default.removeItem(at: VaultStore.directory)
        guard scene != "onboarding" else { phase = .onboarding; return }
        try? await createVault(password: "keybearer-demo-vault", enableQuickUnlock: false)
        if scene == "lock" { lock(); return }
        selection = entries.first { $0.serviceID == (env["KEYBEARER_DEMO_SELECT"] ?? "anthropic") }?.id
        try? await Task.sleep(for: .seconds(1.2))
        switch scene {
        case "quickadd": startQuickAdd(prefill: "sk-ant-api03-Lm4nQ8vX2bK6pR9tW3zY7cH1dF5gJ0aS-demo")
        case "menu": StatusBarController.shared.openMenu()
        case "envimport": envImportOpen = true
        default: break
        }
    }

    var isUnlocked: Bool { phase == .unlocked }
    var selectedEntry: Entry? { entries.first { $0.id == selection } }

    // MARK: Vault lifecycle

    func createVault(password: String, enableQuickUnlock: Bool) async throws {
        let salt = VaultCrypto.randomSalt()
        let iterations = VaultCrypto.defaultIterations
        let key = try await Task.detached(priority: .userInitiated) {
            try VaultCrypto.deriveKey(password: password, salt: salt, iterations: iterations)
        }.value
        self.header = VaultHeader(salt: salt, iterations: iterations)
        self.key = key
        self.db = try VaultDatabase(serialized: nil)
        if VaultStore.isDemo { for e in DemoData.entries { try db?.upsert(e) } }
        try persist()
        if enableQuickUnlock { try? await setQuickUnlock(true) }
        entries = sorted(try db?.fetchAll() ?? [])
        lastActivity = Date()
        phase = .unlocked
    }

    func unlock(password: String) async throws {
        let file = try VaultStore.read()
        let header = try VaultHeader(parsing: file)
        let key = try await Task.detached(priority: .userInitiated) {
            try VaultCrypto.deriveKey(password: password, salt: header.salt, iterations: header.iterations)
        }.value
        try open(file: file, key: key)
    }

    func unlockWithQuickUnlock() async throws {
        try await QuickUnlock.authenticate(reason: t("den Tresor zu entsperren"))
        let key = try QuickUnlock.loadKey()
        try open(file: try VaultStore.read(), key: key)
    }

    private func open(file: Data, key: SymmetricKey) throws {
        let header = try VaultHeader(parsing: file)
        let plain = try VaultCrypto.open(file, key: key)
        let db = try VaultDatabase(serialized: plain)
        self.header = header
        self.key = key
        self.db = db
        entries = sorted(try db.fetchAll())
        favicons = ServiceCatalog.bundledFavicons.merging(db.icons().compactMapValues { NSImage(data: $0) }) { _, vault in vault }
        lastActivity = Date()
        phase = .unlocked
        refreshFavicons()
    }

    func lock() {
        guard phase == .unlocked else { return }
        editing = nil
        db?.close()
        db = nil
        key = nil
        header = nil
        entries = []
        favicons = ServiceCatalog.bundledFavicons
        quickAdd = nil
        envImportOpen = false
        selection = nil
        phase = .locked
    }

    private func persist() throws {
        guard let db, let key, let header else { throw VaultError.notUnlocked }
        let sealed = try VaultCrypto.seal(try db.serialize(), key: key, header: header)
        try VaultStore.write(sealed)
    }

    // MARK: Entries

    func newEntry(_ kind: EntryKind) {
        guard isUnlocked else { return }
        if kind == .apiKey { startQuickAdd(); return }
        editing = .new(kind)
    }

    func isNew(_ entry: Entry) -> Bool { !entries.contains { $0.id == entry.id } }

    func save(_ entry: Entry) {
        var e = entry
        e.title = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
        e.updated = Date()
        mutate {
            try $0.upsert(e)
        }
        selection = e.id
        refreshFavicons()
    }

    // MARK: Import

    func importFromHatch() {
        guard isUnlocked else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.title = t("Server aus Hatch importieren")
        panel.message = t("Wähle die in Hatch exportierte Datei (Server → Exportieren).")
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        do {
            var passphrase: String?
            if HatchImporter.isEncrypted(data) {
                let alert = NSAlert()
                alert.messageText = t("Export-Passwort")
                alert.informativeText = t("Diese Hatch-Datei ist mit einem Passwort geschützt.")
                let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
                alert.accessoryView = field
                alert.addButton(withTitle: t("Importieren"))
                alert.addButton(withTitle: t("Abbrechen"))
                alert.window.initialFirstResponder = field
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                passphrase = field.stringValue
            }
            let servers = try HatchImporter.parse(data, passphrase: passphrase)
            let (new, skipped) = HatchImporter.entries(from: servers, existing: entries)
            mutate { db in for e in new { try db.upsert(e) } }
            var msg = t("%d Server importiert", new.count)
            if skipped > 0 { msg += " · " + t("%d bereits vorhanden", skipped) }
            show(msg)
        } catch {
            show(error.localizedDescription)
        }
    }

    /// Adds entries reviewed in the .env import.
    func importEntries(_ new: [Entry], replaced: [Entry] = []) {
        guard isUnlocked, !(new.isEmpty && replaced.isEmpty) else { return }
        mutate { db in for e in new + replaced { try db.upsert(e) } }
        refreshFavicons()
        var msg = t("%d Keys importiert", new.count)
        if !replaced.isEmpty { msg += " · " + t("%d aktualisiert", replaced.count) }
        show(msg)
    }

    // MARK: JSON export / import (plaintext)

    private struct Backup: Codable {
        var app = "Keybearer"
        var version = 1
        var exported: Date
        var entries: [Entry]
    }

    private static func jsonEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    func exportJSON() {
        guard isUnlocked else { return }
        let warn = NSAlert()
        warn.alertStyle = .critical
        warn.messageText = t("Unverschlüsselter Export")
        warn.informativeText = t("Die Datei enthält ALLE Keys und Passwörter im Klartext und ist nicht verschlüsselt. Jeder, der sie findet, kann sie lesen. Speichere sie nur an einem sicheren Ort und lösche sie danach.")
        warn.addButton(withTitle: t("Im Klartext exportieren"))
        warn.addButton(withTitle: t("Abbrechen"))
        guard warn.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "keybearer-export.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Self.jsonEncoder().encode(Backup(exported: Date(), entries: entries))
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            show(t("%d Einträge exportiert", entries.count))
        } catch {
            show(error.localizedDescription)
        }
    }

    func importJSON() {
        guard isUnlocked else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.title = t("JSON importieren")
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(Backup.self, from: data) else {
            show(t("Datei ist kein Keybearer-Export.")); return
        }
        let known = Set(entries.map(\.id))
        let new = backup.entries.filter { !known.contains($0.id) }
        mutate { db in for e in new { try db.upsert(e) } }
        refreshFavicons()
        var msg = t("%d Einträge importiert", new.count)
        let skipped = backup.entries.count - new.count
        if skipped > 0 { msg += " · " + t("%d bereits vorhanden", skipped) }
        show(msg)
    }

    // MARK: Reset

    /// Deletes the encrypted vault file and starts over with onboarding.
    func resetVault() {
        lock()
        try? FileManager.default.removeItem(at: VaultStore.directory)
        QuickUnlock.disable()
        quickUnlockEnabled = false
        entries = []
        selection = nil
        phase = .onboarding
    }

    // MARK: Quick add (paste-first)

    func startQuickAdd(prefill: String? = nil) {
        guard isUnlocked else { return }
        editing = nil
        quickAdd = QuickAddRequest(text: prefill ?? clipboardCandidate() ?? "")
    }

    /// Clipboard text that looks like a key / server and isn't stored yet.
    func clipboardCandidate() -> String? {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              QuickAddRequest.looksLikeSecret(s) else { return nil }
        let known = entries.contains { $0.fields.contains { $0.value == s } }
        return known ? nil : s
    }

    // MARK: Favicons (opt-in)

    func refreshFavicons() {
        guard fetchFavicons, isUnlocked else { return }
        let missing = Set(entries.compactMap(\.service))
            .filter { $0.icon == nil && favicons[$0.id] == nil && !faviconAttempts.contains($0.id) }
        guard !missing.isEmpty else { return }
        faviconAttempts.formUnion(missing.map(\.id))
        Task {
            for service in missing {
                guard let png = await FaviconFetcher.fetch(domain: service.domain),
                      let image = NSImage(data: png), let db, isUnlocked else { continue }
                try? db.setIcon(png, for: service.id)
                try? persist()
                favicons[service.id] = image
            }
        }
    }

    func delete(_ entry: Entry) {
        mutate { try $0.delete(id: entry.id) }
        if selection == entry.id { selection = nil }
    }

    func deleteAll() {
        mutate { try $0.deleteAll() }
        selection = nil
    }

    func toggleFavorite(_ entry: Entry) {
        var e = entry
        e.favorite.toggle()
        mutate { try $0.upsert(e) }
    }

    private func mutate(_ change: (VaultDatabase) throws -> Void) {
        guard let db else { return }
        do {
            try change(db)
            try persist()
            entries = sorted(try db.fetchAll())
        } catch {
            show(error.localizedDescription)
        }
    }

    private func sorted(_ list: [Entry]) -> [Entry] {
        list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: Settings

    func setQuickUnlock(_ on: Bool) async throws {
        if on {
            guard let key else { throw VaultError.notUnlocked }
            try await QuickUnlock.authenticate(reason: t("Touch ID für Keybearer zu aktivieren"))
            try QuickUnlock.store(key: key)
        } else {
            QuickUnlock.disable()
        }
        quickUnlockEnabled = QuickUnlock.isEnabled
    }

    func changePassword(current: String, new: String) async throws {
        guard let key, let header else { throw VaultError.notUnlocked }
        let check = try await Task.detached {
            try VaultCrypto.deriveKey(password: current, salt: header.salt, iterations: header.iterations)
        }.value
        guard check.rawData == key.rawData else { throw VaultError.wrongPassword }
        let salt = VaultCrypto.randomSalt()
        let iterations = VaultCrypto.defaultIterations
        let newKey = try await Task.detached {
            try VaultCrypto.deriveKey(password: new, salt: salt, iterations: iterations)
        }.value
        self.key = newKey
        self.header = VaultHeader(salt: salt, iterations: iterations)
        try persist()
        try? FileManager.default.removeItem(at: VaultStore.backupURL) // old backup used the old password
        if quickUnlockEnabled { try QuickUnlock.store(key: newKey) }
    }

    // MARK: Clipboard & toast

    func copy(_ value: String, label: String) {
        Clipboard.copy(value, clearAfter: clipboardSeconds)
        let suffix = clipboardSeconds > 0 ? t(" – wird nach %d s gelöscht", clipboardSeconds) : ""
        show(t("%@ kopiert", label) + suffix)
    }

    /// Value a quick copy should take: first secret, otherwise first filled field.
    func quickCopy(_ entry: Entry) {
        guard let f = entry.primarySecret ?? entry.fields.first(where: { !$0.value.isEmpty }) else { return }
        copy(f.value, label: f.displayLabel)
    }

    func copyPrimarySecret() {
        guard let e = selectedEntry, let f = e.primarySecret else { return }
        copy(f.value, label: f.displayLabel)
    }

    func show(_ message: String) {
        toastTask?.cancel()
        withAnimation(.snappy) { toast = message }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { self?.toast = nil }
        }
    }

    // MARK: Auto-lock

    private func startMonitors() {
        let events: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved]
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            self?.lastActivity = Date()
            return event
        }) { monitors.append(m) }

        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIdle() }
        }

        let lockNow: @Sendable (Notification) -> Void = { [weak self] _ in Task { @MainActor in self?.lock() } }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: lockNow)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main, using: lockNow)
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: lockNow)
    }

    private func checkIdle() {
        guard isUnlocked, autoLockMinutes > 0 else { return }
        if Date().timeIntervalSince(lastActivity) > Double(autoLockMinutes * 60) { lock() }
    }
}

enum Clipboard {
    static func copy(_ value: String, clearAfter seconds: Int) {
        let pb = NSPasteboard.general
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        pb.declareTypes([.string, concealed], owner: nil)
        pb.setString(value, forType: .string)
        pb.setString("", forType: concealed) // hint for clipboard managers to skip it
        guard seconds > 0 else { return }
        let count = pb.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds)) {
            if pb.changeCount == count { pb.clearContents() }
        }
    }
}

struct QuickAddRequest: Identifiable {
    let id = UUID()
    var text: String

    static func looksLikeSecret(_ s: String) -> Bool {
        guard !s.contains("\n"), s.count >= 12, s.count <= 600 else { return false }
        if ServerAddress(s) != nil || ServiceCatalog.hasKnownFormat(s) { return true }
        let noSpaces = !s.contains(" ")
        let mixed = s.contains(where: \.isNumber) && s.contains(where: \.isLetter)
        return noSpaces && mixed && s.count >= 20
    }
}
