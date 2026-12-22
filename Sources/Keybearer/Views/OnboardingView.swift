import SwiftUI

struct OnboardingView: View {
    @Environment(AppState.self) private var state
    @State private var step = 0
    @State private var password = ""
    @State private var confirm = ""
    @State private var menuBarOnly = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?
    @Bindable private var loc = Loc.shared

    private enum Field { case password, confirm }
    private var passwordValid: Bool { password.count >= 8 && password == confirm }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            Group {
                switch step {
                case 0: welcome
                case 1: passwordStep
                case 2: modeStep
                default: quickUnlockStep
                }
            }
            .frame(maxWidth: 400)
            .id(step)
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)))
            Spacer(minLength: 20)
            PageDots(count: 4, index: step).padding(.bottom, 26)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BrandBackground())
        .animation(.smooth(duration: 0.4), value: step)
        .overlay(alignment: .topTrailing) {
            Picker("", selection: $loc.language) {
                Text("DE").tag(AppLanguage.de)
                Text("EN").tag(AppLanguage.en)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(16)
        }
        .toolbar(removing: .title)
        .toolbarBackground(.hidden, for: .windowToolbar)
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 26) {
            AppLogo(size: 116)
            VStack(spacing: 8) {
                Text(t("Willkommen bei Keybearer"))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text(t("Deine API-Keys und Server-Zugänge – verschlüsselt auf deinem Mac und in Sekunden griffbereit."))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 14) {
                feature("lock.shield.fill", t("AES-256 verschlüsselt"), t("Eine verschlüsselte SQLite-Datenbank – nur lokal, keine Cloud."))
                feature("touchid", t("Touch ID"), t("Entsperren mit einem Fingertipp statt Passwort."))
                feature("doc.on.doc.fill", t("Ein Klick zum Kopieren"), t("Die Zwischenablage leert sich danach automatisch."))
            }
            .padding(.vertical, 4)
            PrimaryButton(title: t("Los geht's")) { step = 1 }
            Button(t("Aus verschlüsselter Sicherung wiederherstellen …")) { state.restoreFromBackup() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .padding(.top, -10)
        }
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.brand)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var passwordStep: some View {
        VStack(spacing: 22) {
            StepIcon(symbol: "key.fill")
            VStack(spacing: 8) {
                Text(t("Master-Passwort festlegen"))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text(t("Damit wird dein Tresor verschlüsselt. Es wird nirgends gespeichert und kann nicht wiederhergestellt werden."))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                FieldBox(symbol: "lock.fill") {
                    SecureField(t("Master-Passwort (min. 8 Zeichen)"), text: $password)
                        .focused($focus, equals: .password)
                        .onSubmit { focus = .confirm }
                }
                PasswordStrength(password: password).padding(.horizontal, 4)
                FieldBox(symbol: "checkmark.shield.fill") {
                    SecureField(t("Passwort wiederholen"), text: $confirm)
                        .focused($focus, equals: .confirm)
                        .onSubmit { if passwordValid { step = 2 } }
                }
                Text(!confirm.isEmpty && confirm != password ? t("Die Passwörter stimmen nicht überein.") : " ")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            PrimaryButton(title: t("Weiter")) { step = 2 }
                .disabled(!passwordValid)
            Button(t("Zurück")) { step = 0 }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .onAppear { focus = .password }
    }

    private var modeStep: some View {
        VStack(spacing: 22) {
            StepIcon(symbol: "menubar.rectangle")
            VStack(spacing: 8) {
                Text(t("Wie möchtest du Keybearer nutzen?"))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(t("Du kannst das jederzeit in den Einstellungen ändern."))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                modeCard("dock.rectangle", t("Mit Dock-Symbol"),
                         t("Keybearer erscheint im Dock und öffnet sein Fenster beim Start. Das Menüleisten-Symbol bleibt zusätzlich erhalten."),
                         selected: !menuBarOnly) { menuBarOnly = false }
                modeCard("menubar.rectangle", t("Nur Menüleiste"),
                         t("Kein Dock-Symbol, kein Fenster beim Start. Alles läuft über das Menüleisten-Symbol: suchen, kopieren, entsperren."),
                         selected: menuBarOnly) { menuBarOnly = true }
            }
            PrimaryButton(title: t("Weiter")) { step = 3 }
            Button(t("Zurück")) { step = 1 }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
    }

    private func modeCard(_ symbol: String, _ title: String, _ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.brand)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.semibold)
                    Text(text).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.brand : Color.secondary.opacity(0.5))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.brand : Color.secondary.opacity(0.25), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var quickUnlockStep: some View {
        let available = QuickUnlock.isAvailable
        return VStack(spacing: 22) {
            StepIcon(symbol: "touchid")
            VStack(spacing: 8) {
                Text(t("Schneller entsperren"))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text(available
                     ? t("Entsperre Keybearer mit Touch ID, statt jedes Mal dein Master-Passwort einzugeben. Der Schlüssel liegt im macOS-Schlüsselbund und wird erst nach deinem Fingerabdruck freigegeben.")
                     : t("Auf diesem Mac ist Touch ID gerade nicht verfügbar. Du kannst es später in den Einstellungen aktivieren."))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 12) {
                PrimaryButton(title: available ? t("Touch ID aktivieren") : t("Tresor erstellen"),
                              systemImage: available ? "touchid" : "lock.fill",
                              busy: busy) { finish(quick: available) }
                if available {
                    Button(t("Nur mit Passwort")) { finish(quick: false) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(busy)
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
            Button(t("Zurück")) { step = 2 }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .disabled(busy)
        }
    }

    private func finish(quick: Bool) {
        busy = true
        error = nil
        Task {
            do {
                state.menuBarOnly = menuBarOnly
                try await state.createVault(password: password, enableQuickUnlock: quick)
                password = ""; confirm = ""
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
