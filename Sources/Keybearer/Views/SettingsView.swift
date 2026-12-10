import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @State private var changingPassword = false
    @State private var error: String?
    @Bindable private var loc = Loc.shared

    var body: some View {
        @Bindable var state = state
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
            }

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

            Section(t("Master-Passwort")) {
                Button(t("Passwort ändern …")) { changingPassword = true }
                    .disabled(!state.isUnlocked)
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

            if let error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $changingPassword) { ChangePasswordView() }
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
