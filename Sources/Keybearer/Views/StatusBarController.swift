import AppKit
import SwiftUI

/// Native menu bar menu (real NSMenu) with a search field on top.
/// Click an entry (or ↩) → its key / password is copied. Hold ⌥ → SSH command for servers.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate, NSSearchFieldDelegate {
    static let shared = StatusBarController()

    weak var state: AppState?
    var openWindow: OpenWindowAction?
    var openSettings: OpenSettingsAction?

    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private let searchField = NSSearchField()
    private lazy var searchItem: NSMenuItem = {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 34))
        searchField.frame = NSRect(x: 12, y: 5, width: 276, height: 24)
        searchField.autoresizingMask = [.width]
        searchField.delegate = self
        searchField.focusRingType = .none
        container.addSubview(searchField)
        let item = NSMenuItem()
        item.view = container
        return item
    }()
    private var results: [Entry] = []
    private static let maxVisible = 12

    // MARK: Setup

    func install(state: AppState) {
        self.state = state
        menu.delegate = self
        menu.autoenablesItems = false
        setVisible(state.showMenuBarIcon)
    }

    /// Demo/screenshot helper: shows the menu at a fixed spot near the top-right of the main screen.
    func openMenu() {
        guard let screen = NSScreen.main else { return }
        menuWillOpen(menu)
        menu.popUp(positioning: nil, at: NSPoint(x: screen.frame.maxX - 360, y: screen.visibleFrame.maxY - 8), in: nil)
    }

    func setVisible(_ visible: Bool) {
        if visible, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.menu = menu
            statusItem = item
            updateIcon()
        } else if !visible, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    func updateIcon(symbol: String? = nil) {
        let name = symbol ?? ((state?.isUnlocked ?? false) ? "key.horizontal.fill" : "key.horizontal")
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Keybearer")
        image?.isTemplate = true
        statusItem?.button?.image = image
    }

    // MARK: NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        searchField.stringValue = ""
        searchField.placeholderString = t("Suchen")
        if state?.isUnlocked == true { state?.noteActivity() }
        rebuild()
        if state?.isUnlocked == true {
            DispatchQueue.main.async { [weak self] in self?.focusSearchField() }
        }
    }

    /// Don't keep decrypted entries around longer than the menu is open.
    func menuDidClose(_ menu: NSMenu) { results = [] }

    func controlTextDidChange(_ obj: Notification) {
        state?.noteActivity()
        rebuild(keepSearchField: true)
        focusSearchField()
    }

    /// Only explicit keys act: ↩ copies, ↑/↓ move the highlight, Esc closes.
    /// (Clearing the field must never trigger a copy.)
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            searchSubmitted(); return true
        case #selector(NSResponder.moveDown(_:)):
            moveHighlight(1); return true
        case #selector(NSResponder.moveUp(_:)):
            moveHighlight(-1); return true
        case #selector(NSResponder.cancelOperation(_:)):
            menu.cancelTracking(); return true
        default:
            return false
        }
    }

    private func moveHighlight(_ delta: Int) {
        let entryItems = menu.items.filter { $0.representedObject is UUID && !$0.isAlternate && $0.isEnabled }
        guard !entryItems.isEmpty else { return }
        let current = menu.highlightedItem.flatMap { item in entryItems.firstIndex { $0 === item } }
        let next = current.map { min(max($0 + delta, 0), entryItems.count - 1) } ?? (delta > 0 ? 0 : entryItems.count - 1)
        let sel = NSSelectorFromString("highlightItem:")
        if menu.responds(to: sel) { menu.perform(sel, with: entryItems[next]) }
        focusSearchField()
    }

    /// Keeps typing in the field (otherwise NSMenu's type-to-select grabs the keys).
    private func focusSearchField() {
        guard let window = searchField.window else { return }
        if searchField.currentEditor() == nil { window.makeFirstResponder(searchField) }
        let end = (searchField.stringValue as NSString).length
        searchField.currentEditor()?.selectedRange = NSRange(location: end, length: 0)
    }

    // MARK: Building

    private func rebuild(keepSearchField: Bool = false) {
        guard let state else { return }
        if keepSearchField, state.isUnlocked, menu.items.first === searchItem {
            // Only replace what's below the search field so it never loses focus.
            while menu.items.count > 1 { menu.removeItem(at: menu.items.count - 1) }
            addEntries(state)
            addFooter(state)
            return
        }
        menu.removeAllItems()

        switch state.phase {
        case .onboarding:
            menu.addItem(action(t("Keybearer einrichten …"), #selector(openMain)))
        case .locked:
            let header = NSMenuItem(title: t("Keybearer ist gesperrt"), action: nil, keyEquivalent: "")
            header.isEnabled = false
            header.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
            menu.addItem(header)
            if state.quickUnlockEnabled {
                let touch = action(t("Mit Touch ID entsperren"), #selector(unlockTouchID))
                touch.image = NSImage(systemSymbolName: "touchid", accessibilityDescription: nil)
                menu.addItem(touch)
            }
            menu.addItem(action(t("Mit Passwort entsperren …"), #selector(openMain)))
        case .unlocked:
            menu.addItem(searchItem)
            addEntries(state)
        }
        addFooter(state)
    }

    private func addFooter(_ state: AppState) {
        menu.addItem(.separator())
        if state.isUnlocked {
            let add = action(t("Neuer Eintrag …"), #selector(addFromClipboard))
            add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
            menu.addItem(add)
        }
        menu.addItem(action(t("Keybearer öffnen"), #selector(openMain)))
        let coffee = action(t("Spendier mir einen Kaffee …"), #selector(openDonate))
        coffee.image = NSImage(systemSymbolName: "cup.and.saucer", accessibilityDescription: nil)
        if state.isUnlocked {
            menu.addItem(action(t("Sperren"), #selector(lockVault), key: "l"))
        }
        menu.addItem(action(t("Einstellungen …"), #selector(showSettings), key: ","))
        menu.addItem(action(t("Über Keybearer"), #selector(showAbout)))
        menu.addItem(coffee)
        menu.addItem(.separator())
        menu.addItem(action(t("Keybearer beenden"), #selector(quit), key: "q"))
    }

    private func addEntries(_ state: AppState) {
        let query = searchField.stringValue
        results = state.entries
            .filter { $0.matches(query) }
            .sorted { ($0.favorite ? 0 : 1, $0.title.lowercased()) < ($1.favorite ? 0 : 1, $1.title.lowercased()) }

        if results.isEmpty {
            let empty = NSMenuItem(title: state.entries.isEmpty ? t("Noch keine Einträge.") : t("Keine Treffer"),
                                   action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }

        let visible = Array(results.prefix(Self.maxVisible))
        let groups: [(String, [Entry])] = query.isEmpty
            ? [(t("Favoriten"), visible.filter(\.favorite))]
                + EntryKind.allCases.map { k in (k.plural, visible.filter { !$0.favorite && $0.kind == k }) }
            : [(t("Treffer"), visible)]

        for (title, entries) in groups where !entries.isEmpty {
            menu.addItem(.sectionHeader(title: title))
            for entry in entries { addEntryItems(entry) }
        }

        if results.count > visible.count {
            let more = NSMenuItem(title: t("%d weitere – tippen zum Suchen", results.count - visible.count),
                                  action: nil, keyEquivalent: "")
            more.isEnabled = false
            menu.addItem(more)
        }
    }

    private func addEntryItems(_ entry: Entry) {
        let copyLabel = (entry.primarySecret ?? entry.fields.first { !$0.value.isEmpty })?.displayLabel
        let item = NSMenuItem(title: entry.title, action: #selector(copyEntry(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = entry.id
        item.subtitle = entry.expiryWarning.map { "⚠︎ \($0) · \(entry.rowSubtitle)" } ?? entry.rowSubtitle
        item.image = icon(for: entry)
        item.isEnabled = copyLabel != nil
        if let copyLabel { item.toolTip = t("%@ kopieren", copyLabel) }
        menu.addItem(item)

        // ⌥ → terminal variant (SSH command / export VAR=…)
        if entry.sshCommand != nil || entry.envExport != nil {
            let isSSH = entry.sshCommand != nil
            let alt = NSMenuItem(title: isSSH ? t("SSH-Befehl kopieren") : t("Als export kopieren"),
                                 action: isSSH ? #selector(copySSH(_:)) : #selector(copyExport(_:)), keyEquivalent: "")
            alt.target = self
            alt.representedObject = entry.id
            alt.subtitle = isSSH ? entry.sshCommand : "export \(entry.envName)=…"
            alt.image = icon(for: entry)
            alt.keyEquivalentModifierMask = .option
            alt.isAlternate = true
            menu.addItem(alt)
        }
        // ⌘ → open docs
        if let docs = entry.service?.docsURL {
            let alt = NSMenuItem(title: t("Doku öffnen"), action: #selector(openDocs(_:)), keyEquivalent: "")
            alt.target = self
            alt.representedObject = docs
            alt.subtitle = entry.service?.name
            alt.image = icon(for: entry)
            alt.keyEquivalentModifierMask = .command
            alt.isAlternate = true
            menu.addItem(alt)
        }
    }

    private func action(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    private func icon(for entry: Entry) -> NSImage {
        let service = entry.service
        let favicon = entry.serviceID.flatMap { state?.favicons[$0] }
        let logo = service.flatMap(ServiceCatalog.logo(for:))
        let tint = NSColor(service?.tint ?? entry.kind.tint)
        let glyphColor: NSColor = (service?.isLightColor ?? false) ? NSColor.black.withAlphaComponent(0.78) : .white
        let letter = entry.title.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "•"
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            if logo == nil, let favicon {
                NSColor.white.setFill(); path.fill()
                NSGraphicsContext.saveGraphicsState(); path.addClip()
                favicon.draw(in: rect.insetBy(dx: 3, dy: 3))
                NSGraphicsContext.restoreGraphicsState()
                return true
            }
            tint.setFill()
            path.fill()
            if let logo {
                let glyph = NSImage(size: rect.size, flipped: false) { r in
                    logo.draw(in: r.insetBy(dx: 5, dy: 5))
                    glyphColor.set()
                    r.fill(using: .sourceAtop)
                    return true
                }
                glyph.draw(in: rect)
                return true
            }
            let base = NSFont.systemFont(ofSize: 12, weight: .bold)
            let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 12) } ?? base
            let text = NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: NSColor.white])
            let size = text.size()
            text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
        return image
    }

    // MARK: Actions

    private func searchSubmitted() {
        let target = (menu.highlightedItem?.representedObject as? UUID)
            .flatMap { id in results.first { $0.id == id } } ?? results.first
        guard let target else { return }
        menu.cancelTracking()
        copy(target)
    }

    @objc private func copyEntry(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let entry = state?.entries.first(where: { $0.id == id }) else { return }
        copy(entry)
    }

    @objc private func copySSH(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let ssh = state?.entries.first(where: { $0.id == id })?.sshCommand else { return }
        state?.copy(ssh, label: t("SSH-Befehl"))
        flashCopied()
    }

    @objc private func copyExport(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let export = state?.entries.first(where: { $0.id == id })?.envExport else { return }
        state?.copy(export, label: t("Umgebungsvariable"))
        flashCopied()
    }

    @objc private func openDonate() { NSWorkspace.shared.open(AboutView.donateURL) }

    @objc private func openDocs(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func addFromClipboard() {
        openMain()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.state?.startQuickAdd()
        }
    }

    private func copy(_ entry: Entry) {
        if state?.quickCopy(entry) == true { flashCopied() }
    }

    /// Brief checkmark in the menu bar as copy feedback.
    private func flashCopied() {
        updateIcon(symbol: "checkmark.circle.fill")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.updateIcon() }
    }

    @objc private func unlockTouchID() {
        Task {
            do {
                try await state?.unlockWithQuickUnlock()
                statusItem?.button?.performClick(nil) // reopen menu, now unlocked
            } catch {
                openMain()
            }
        }
    }

    @objc private func openMain() {
        NSApp.activate()
        openWindow?(id: "main")
    }

    /// Menu commands stay available without a window; their sheets need one.
    func showMainIfClosed() {
        let open = NSApp?.windows.contains { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible } ?? true
        if !open { openMain() }
    }

    @objc private func lockVault() { state?.lock() }

    @objc private func showSettings() {
        NSApp.activate()
        openSettings?()
    }

    @objc private func showAbout() {
        NSApp.activate()
        openWindow?(id: "about")
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
