import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow
    @State private var changingPassword = false
    @State private var confirmingDeleteAll = false
    @State private var confirmingReset = false
    @State private var error: String?
    @Bindable private var loc = Loc.shared

    var body: some View {
        @Bindable var state = state
        TabView {
            Form {
                Section(t("Allgemein")) {
                    Picker(selection: $loc.language) {
                        ForEach(AppLanguage.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Label(t("Sprache"), systemImage: "globe")
                    }
                    Toggle(isOn: $state.showMenuBarIcon) {
                        Label(t("Symbol in der Menüleiste"), systemImage: "menubar.rectangle")
                    }
                    .disabled(state.menuBarOnly)
                    Toggle(isOn: $state.menuBarOnly) {
                        Label(t("Nur Menüleiste (kein Dock-Symbol)"), systemImage: "dock.rectangle")
                    }
                }

                Section {
                    Toggle(isOn: $state.fetchFavicons) {
                        Label(t("Fehlende Logos aus dem Internet laden"), systemImage: "photo.badge.arrow.down")
                    }
                } header: {
                    Text(t("Logos"))
                } footer: {
                    Text(t("Über 130 Logos sind fest eingebaut und offline. Ist diese Option an, lädt Keybearer für die übrigen Dienste einmalig das Icon direkt von deren Website und speichert es verschlüsselt im Tresor. Es wird nur die Domain des Dienstes kontaktiert, nie dein Key."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label(t("Allgemein"), systemImage: "gearshape") }

            Form {
                Section(t("Sicherheit")) {
                    Toggle(isOn: Binding(
                        get: { state.quickUnlockEnabled },
                        set: { on in
                            Task {
                                do { try await state.setQuickUnlock(on) }
                                catch { self.error = error.localizedDescription }
                            }
                        })) {
                        Label(t("Mit Touch ID entsperren"), systemImage: "touchid")
                    }
                    .disabled(!state.isUnlocked || !QuickUnlock.isAvailable)

                    Picker(selection: $state.autoLockMinutes) {
                        Text(t("Nach 1 Minute")).tag(1)
                        Text(t("Nach 5 Minuten")).tag(5)
                        Text(t("Nach 15 Minuten")).tag(15)
                        Text(t("Nach 1 Stunde")).tag(60)
                        Text(t("Nie")).tag(0)
                    } label: {
                        Label(t("Automatisch sperren"), systemImage: "lock.rotation")
                    }

                    Picker(selection: $state.clipboardSeconds) {
                        Text(t("Nach 15 Sekunden")).tag(15)
                        Text(t("Nach 30 Sekunden")).tag(30)
                        Text(t("Nach 90 Sekunden")).tag(90)
                        Text(t("Nie")).tag(0)
                    } label: {
                        Label(t("Zwischenablage leeren"), systemImage: "doc.on.clipboard")
                    }
                }

                Section(t("Master-Passwort")) {
                    Button(t("Passwort ändern …")) { changingPassword = true }
                        .disabled(!state.isUnlocked)
                }

                if let error {
                    Text(error).foregroundStyle(.red).font(.callout)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label(t("Sicherheit"), systemImage: "lock.shield") }

            Form {
                Section(t("Sicherung")) {
                    Button(t("Verschlüsselte Sicherung speichern …")) { state.exportBackup() }
                        .disabled(!state.isUnlocked)
                    Button(t("Aus verschlüsselter Sicherung importieren …")) { state.importBackup() }
                        .disabled(!state.isUnlocked)
                }

                Section(t("Daten")) {
                    Button(t("Keys aus .env importieren …")) {
                        NSApp.keyWindow?.close()
                        openWindow(id: "main")
                        NSApp.activate()
                        state.envImportOpen = true
                    }
                    .disabled(!state.isUnlocked)
                    Button(t("Keys als .env exportieren …")) {
                        NSApp.keyWindow?.close()
                        openWindow(id: "main")
                        NSApp.activate()
                        state.envExportOpen = true
                    }
                    .disabled(!state.isUnlocked)
                    Button(t("Als JSON exportieren (Klartext) …")) { state.exportJSON() }
                        .disabled(!state.isUnlocked)
                    Button(t("Aus JSON importieren …")) { state.importJSON() }
                        .disabled(!state.isUnlocked)
                    Button(t("Alle Keys löschen …"), role: .destructive) { confirmingDeleteAll = true }
                        .disabled(!state.isUnlocked || state.entries.isEmpty)
                    Button(t("Tresor löschen und neu aufsetzen …"), role: .destructive) { confirmingReset = true }
                }

                Section {
                    LabeledContent(t("Speicherort")) {
                        Text(VaultStore.fileURL.path(percentEncoded: false))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .lineLimit(2)
                    }
                    Button(t("Im Finder zeigen")) {
                        NSWorkspace.shared.activateFileViewerSelecting([VaultStore.fileURL])
                    }
                } header: {
                    Text(t("Tresor"))
                } footer: {
                    Text(t("AES-256-GCM, Schlüssel per PBKDF2-SHA256 (1 Mio. Runden) aus deinem Master-Passwort. Die SQLite-Datenbank existiert entschlüsselt nur im Arbeitsspeicher. Vor jedem Speichern wird eine Sicherung (.bak) angelegt."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label(t("Daten"), systemImage: "externaldrive") }
        }
        .frame(width: 520, height: 520)
        .toastOverlay()
        .sheet(isPresented: $changingPassword) { ChangePasswordView() }
        .alert(t("Tresor löschen und neu aufsetzen?"), isPresented: $confirmingReset) {
            Button(t("Tresor löschen"), role: .destructive) { state.resetVault() }
            Button(t("Abbrechen"), role: .cancel) {}
        } message: {
            Text(t("Die Tresor-Datei wird endgültig gelöscht, inklusive Sicherung. Danach legst du ein neues Master-Passwort fest. Exportiere vorher, falls du die Daten behalten willst."))
        }
        .alert(t("Alle Keys löschen?"), isPresented: $confirmingDeleteAll) {
            Button(t("Alle löschen"), role: .destructive) { state.deleteAll() }
            Button(t("Abbrechen"), role: .cancel) {}
        } message: {
            Text(t("Bist du sicher? Alle Einträge werden endgültig gelöscht und können nicht wiederhergestellt werden."))
        }
    }
}

struct ChangePasswordView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""
    @State private var busy = false
    @State private var error: String?

    private var valid: Bool { !current.isEmpty && new.count >= 8 && new == confirm }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(t("Master-Passwort ändern")).font(.title3.weight(.semibold))
            SecureField(t("Aktuelles Passwort"), text: $current)
            SecureField(t("Neues Passwort (min. 8 Zeichen)"), text: $new)
            PasswordStrength(password: new)
            SecureField(t("Neues Passwort wiederholen"), text: $confirm)
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(t("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    busy = true
                    Task {
                        do {
                            try await state.changePassword(current: current, new: new)
                            state.show(t("Master-Passwort geändert"))
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                        busy = false
                    }
                } label: {
                    if busy { ProgressView().controlSize(.small) } else { Text(t("Ändern")) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!valid || busy)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(24)
        .frame(width: 380)
    }
}
