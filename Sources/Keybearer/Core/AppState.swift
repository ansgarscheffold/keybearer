import SwiftUI
import CryptoKit
import AppKit
import UniformTypeIdentifiers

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
    var toastIsError = false
    var pendingDelete: Entry?
    var quickAdd: QuickAddRequest?
    var envImportOpen = false
    var envImportText: String?
    var envExportOpen = false
    /// Counted up by ⌘F; the main view then focuses its search field.
    var searchFocusRequests = 0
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
    /// A failed save must not go unnoticed behind a sheet, hence an alert. Replaced in the tests.
    @ObservationIgnored var onSaveError: (Error) -> Void = { error in
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = t("Änderung konnte nicht gespeichert werden")
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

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
        entries = prepared(try db?.fetchAll() ?? [])
        lastActivity = Date()
        phase = .unlocked
    }

    func unlock(password: String) async throws {
        // A damaged or missing vault file has no usable header; the backup carries the same salt.
        let header: VaultHeader
        do { header = try VaultHeader(parsing: try VaultStore.read()) }
        catch {
            guard let backup = try? Data(contentsOf: VaultStore.backupURL),
                  let h = try? VaultHeader(parsing: backup) else { throw error }
            header = h
        }
        let key = try await Task.detached(priority: .userInitiated) {
            try VaultCrypto.deriveKey(password: password, salt: header.salt, iterations: header.iterations)
        }.value
        try openStored(key: key)
    }

    func unlockWithQuickUnlock() async throws {
        try await QuickUnlock.authenticate(reason: t("den Tresor zu entsperren"))
        try openStored(key: try QuickUnlock.loadKey())
    }

    /// Opens the vault file. If it is damaged or missing but the key fits the automatic backup,
    /// the backup takes over (a wrong password fits neither, so this cannot hide a typo).
    private func openStored(key: SymmetricKey) throws {
        do {
            try open(file: try VaultStore.read(), key: key)
        } catch {
            guard let backup = try? Data(contentsOf: VaultStore.backupURL),
                  (try? VaultCrypto.open(backup, key: key)) != nil else { throw error }
            try VaultStore.restoreBackup(backup)
            try open(file: backup, key: key)
            show(t("Tresor-Datei war beschädigt – letzte Sicherung wurde geladen"), error: true)
        }
    }

    private func open(file: Data, key: SymmetricKey) throws {
        let header = try VaultHeader(parsing: file)
        let plain = try VaultCrypto.open(file, key: key)
        let db = try VaultDatabase(serialized: plain)
        self.header = header
        self.key = key
        self.db = db
        entries = prepared(try db.fetchAll())
        // Downloaded icons only fill gaps: a logo that ships with the app by now is the better one.
        favicons = ServiceCatalog.bundledFavicons.merging(db.icons().compactMapValues { NSImage(data: $0) }) { bundled, _ in bundled }
        lastActivity = Date()
        phase = .unlocked
        refreshFavicons()
    }

    func lock() {
        guard phase == .unlocked else { return }
        editing = nil
        pendingDelete = nil
        envImportText = nil
        envExportOpen = false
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
        StatusBarController.shared.showMainIfClosed()
        if kind == .apiKey { startQuickAdd(); return }
        editing = .new(kind)
    }

    func isNew(_ entry: Entry) -> Bool { !entries.contains { $0.id == entry.id } }

    /// Opens the editor with a copy; nothing is stored until it is saved.
    func duplicate(_ entry: Entry) {
        var e = entry
        e.id = UUID()
        e.fields = e.fields.map { EntryField(label: $0.label, value: $0.value, isSecret: $0.isSecret) }
        e.title = freeTitle(entry.title)
        e.created = Date()
        e.updated = Date()
        e.favorite = false
        editing = e
    }

    /// "Stripe" → "Stripe 2" if the name is taken.
    func freeTitle(_ base: String, excluding id: UUID? = nil) -> String {
        let taken = Set(entries.filter { $0.id != id }.map { $0.title.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var n = 2
        while taken.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    /// Name used when the field is left blank; empty if none can be derived.
    func automaticTitle(for entry: Entry) -> String {
        let base = entry.derivedTitle
        return base.isEmpty ? "" : freeTitle(base, excluding: entry.id)
    }

    /// The entry with the automatic name filled in if none was typed.
    func titled(_ entry: Entry) -> Entry {
        guard entry.title.trimmingCharacters(in: .whitespaces).isEmpty else { return entry }
        var e = entry
        e.title = automaticTitle(for: entry)
        return e
    }

    /// Entry that already holds this secret.
    func entry(withSecret value: String) -> Entry? {
        guard !value.isEmpty else { return nil }
        return entries.first { $0.fields.contains { $0.isSecret && $0.value == value } }
    }

    /// False if the vault file could not be written; the entry is then unchanged.
    @discardableResult
    func save(_ entry: Entry) -> Bool {
        var e = entry
        e.title = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
        e.updated = Date()
        guard mutate({ try $0.upsert(e) }) else { return false }
        selection = e.id
        refreshFavicons()
        return true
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
                passphrase = askPassword(title: t("Export-Passwort"),
                                         text: t("Diese Hatch-Datei ist mit einem Passwort geschützt."))
                guard passphrase != nil else { return }
            }
            let servers = try HatchImporter.parse(data, passphrase: passphrase)
            let (new, skipped) = HatchImporter.entries(from: servers, existing: entries)
            guard mutate({ db in for e in new { try db.upsert(e) } }) else { return }
            var msg = t("%d Server importiert", new.count)
            if skipped > 0 { msg += " · " + t("%d bereits vorhanden", skipped) }
            show(msg)
        } catch {
            show(error.localizedDescription, error: true)
        }
    }

    /// Adds entries reviewed in the .env import.
    func importEntries(_ new: [Entry], replaced: [Entry] = []) {
        guard isUnlocked, !(new.isEmpty && replaced.isEmpty) else { return }
        guard mutate({ db in for e in new + replaced { try db.upsert(e) } }) else { return }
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
        // The vault may have locked itself while the panel was open → never write an empty export.
        guard panel.runModal() == .OK, let url = panel.url, isUnlocked else { return }
        do {
            let data = try Self.jsonEncoder().encode(Backup(exported: Date(), entries: entries))
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            show(t("%d Einträge exportiert", entries.count))
        } catch {
            show(error.localizedDescription, error: true)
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
            show(t("Datei ist kein Keybearer-Export."), error: true); return
        }
        merge(backup.entries)
    }

    /// Adds entries that are not in the vault yet; existing ones are never overwritten.
    private func merge(_ list: [Entry]) {
        let known = Set(entries.map(\.id))
        let new = list.filter { !known.contains($0.id) }
        guard mutate({ db in for e in new { try db.upsert(e) } }) else { return }
        refreshFavicons()
        var msg = t("%d Einträge importiert", new.count)
        let skipped = list.count - new.count
        if skipped > 0 { msg += " · " + t("%d bereits vorhanden", skipped) }
        show(msg)
    }

    // MARK: Encrypted backup

    static let backupType = UTType(filenameExtension: "keybearer") ?? .data

    /// Saves a copy of the encrypted vault file. It opens with the current master password.
    func exportBackup() {
        guard isUnlocked else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.backupType]
        panel.nameFieldStringValue = "Keybearer \(Date().formatted(.iso8601.year().month().day())).keybearer"
        panel.message = t("Verschlüsselt mit deinem aktuellen Master-Passwort.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try writeBackup(to: url)
            show(t("Verschlüsselte Sicherung gespeichert"))
        } catch {
            show(error.localizedDescription, error: true)
        }
    }

    func writeBackup(to url: URL) throws {
        let data = try VaultStore.read()
        _ = try VaultHeader(parsing: data)
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// Adds the missing entries of an encrypted backup to the open vault.
    func importBackup() {
        guard isUnlocked, let data = pickBackup() else { return }
        // Same master password as now → no need to ask for it.
        if let key, let list = try? Self.entries(inBackup: data, key: key) { merge(list); return }
        guard let password = askPassword(title: t("Passwort der Sicherung"),
                                         text: t("Das Master-Passwort, das beim Erstellen der Sicherung galt.")) else { return }
        Task {
            do { try await mergeBackup(data, password: password) }
            catch { show(error.localizedDescription, error: true) }
        }
    }

    func mergeBackup(_ data: Data, password: String) async throws {
        let header = try VaultHeader(parsing: data)
        let key = try await Task.detached(priority: .userInitiated) {
            try VaultCrypto.deriveKey(password: password, salt: header.salt, iterations: header.iterations)
        }.value
        let list = try Self.entries(inBackup: data, key: key)
        guard isUnlocked else { throw VaultError.notUnlocked }
        merge(list)
    }

    private static func entries(inBackup data: Data, key: SymmetricKey) throws -> [Entry] {
        try VaultDatabase(serialized: try VaultCrypto.open(data, key: key)).fetchAll()
    }

    /// First launch on a new Mac: use an existing backup as the vault, then unlock it with its password.
    func restoreFromBackup() {
        guard phase == .onboarding, let data = pickBackup() else { return }
        do { try adoptBackup(data) } catch { show(error.localizedDescription, error: true) }
    }

    func adoptBackup(_ data: Data) throws {
        guard phase == .onboarding, !VaultStore.exists else { return }
        _ = try VaultHeader(parsing: data)
        try VaultStore.write(data)
        phase = .locked
    }

    private func pickBackup() -> Data? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.backupType]
        panel.title = t("Verschlüsselte Sicherung wählen")
        panel.message = t("Wähle eine .keybearer-Datei.")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let data = try Data(contentsOf: url)
            _ = try VaultHeader(parsing: data)
            return data
        } catch {
            show(error.localizedDescription, error: true)
            return nil
        }
    }

    private func askPassword(title: String, text: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: t("Importieren"))
        alert.addButton(withTitle: t("Abbrechen"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    // MARK: .env export

    func saveEnvFile(_ list: [Entry]) -> Bool {
        let text = EnvExporter.render(list) // before the panel: the vault may lock while it is open
        let panel = NSSavePanel()
        panel.nameFieldStringValue = ".env"
        panel.showsHiddenFiles = true
        panel.message = t("Die Datei enthält die Keys im Klartext. Nicht in Git einchecken.")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            show(t("%d Keys exportiert", list.count))
            return true
        } catch {
            show(error.localizedDescription, error: true)
            return false
        }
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
        StatusBarController.shared.showMainIfClosed()
        editing = nil
        if let prefill, EnvImporter.looksLikeKeyList(prefill) {
            envImportText = prefill
            envImportOpen = true
            return
        }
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
        guard mutate({ try $0.delete(id: entry.id) }) else { return }
        if selection == entry.id { selection = nil }
    }

    func deleteAll() {
        guard mutate({ try $0.deleteAll() }) else { return }
        selection = nil
    }

    func toggleFavorite(_ entry: Entry) {
        var e = entry
        e.favorite.toggle()
        mutate { try $0.upsert(e) }
    }

    /// Applies a change and writes the vault. If either fails, the in-memory database goes back
    /// to its previous state, so the app never shows or later saves something half-done.
    @discardableResult
    private func mutate(_ change: (VaultDatabase) throws -> Void) -> Bool {
        do {
            guard let db else { throw VaultError.notUnlocked }
            let snapshot = try db.serialize()
            do {
                try change(db)
                try persist()
            } catch {
                if let previous = try? VaultDatabase(serialized: snapshot) { db.close(); self.db = previous }
                throw error
            }
            entries = prepared(try db.fetchAll())
            return true
        } catch {
            onSaveError(error)
            return false
        }
    }

    /// Sorted for display, with services filled in that the catalog has learned since.
    private func prepared(_ list: [Entry]) -> [Entry] {
        list.map(\.withInferredService).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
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
        guard isUnlocked, self.header?.salt == header.salt else { throw VaultError.notUnlocked } // locked meanwhile
        self.key = newKey
        self.header = VaultHeader(salt: salt, iterations: iterations)
        do { try persist() } catch {
            // The file still has the old password, so keep using it.
            self.key = key
            self.header = header
            throw error
        }
        // Both were encrypted with the old password.
        for url in [VaultStore.backupURL, VaultStore.damagedURL] { try? FileManager.default.removeItem(at: url) }
        if quickUnlockEnabled {
            // The password is changed either way; without the new key Touch ID is switched off instead of failing later.
            do { try QuickUnlock.store(key: newKey) } catch { QuickUnlock.disable(); quickUnlockEnabled = false }
        }
    }

    // MARK: Clipboard & toast

    func copy(_ value: String, label: String) {
        noteActivity() // clicks inside the menu bar menu don't reach the event monitor
        Clipboard.copy(value, clearAfter: clipboardSeconds)
        let suffix = clipboardSeconds > 0 ? t(" – wird nach %d s gelöscht", clipboardSeconds) : ""
        show(t("%@ kopiert", label) + suffix)
    }

    /// Value a quick copy should take: first secret, otherwise first filled field.
    @discardableResult
    func quickCopy(_ entry: Entry) -> Bool {
        guard let f = entry.primarySecret ?? entry.fields.first(where: { !$0.value.isEmpty }) else { return false }
        copy(f.value, label: f.displayLabel)
        return true
    }

    func copyPrimarySecret() {
        guard let e = selectedEntry, let f = e.primarySecret else { return }
        copy(f.value, label: f.displayLabel)
    }

    func show(_ message: String, error: Bool = false) {
        toastTask?.cancel()
        toastIsError = error
        withAnimation(.snappy) { toast = message }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(error ? 6 : 2.4))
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
        NSWorkspace.shared.notificationCenter.addObserver( // fast user switching
            forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main, using: lockNow)
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: lockNow)
    }

    func noteActivity() { lastActivity = Date() }

    private func checkIdle() {
        guard isUnlocked, autoLockMinutes > 0 else { return }
        if Date().timeIntervalSince(lastActivity) > Double(autoLockMinutes * 60) { lock() }
    }
}

@MainActor
enum Clipboard {
    /// Change count of a copied secret that still has to be cleared.
    private static var pending: Int?

    static func copy(_ value: String, clearAfter seconds: Int, to pb: NSPasteboard = .general) {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        pb.prepareForNewContents(with: .currentHostOnly) // no Universal Clipboard: secrets stay on this Mac
        pb.setString(value, forType: .string)
        pb.setString("", forType: concealed) // hint for clipboard managers to skip it
        pending = seconds > 0 ? pb.changeCount : nil
        guard seconds > 0 else { return }
        let count = pb.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds)) {
            if pending == count { clearPending(pb) }
        }
    }

    /// Clears our secret unless something else was copied since. Also runs on quit, when the timer would be lost.
    static func clearPending(_ pb: NSPasteboard = .general) {
        if let pending, pb.changeCount == pending { pb.clearContents() }
        pending = nil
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
