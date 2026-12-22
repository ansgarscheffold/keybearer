import SwiftUI
import AppKit

struct LockView: View {
    @Environment(AppState.self) private var state
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var shakes: CGFloat = 0
    @State private var prompting = false
    @State private var lastPrompt = Date.distantPast
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 24) {
            AppLogo(size: 108)
            VStack(spacing: 6) {
                Text("Keybearer")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text(t("Dein Tresor ist gesperrt."))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                FieldBox(symbol: "lock.fill") {
                    SecureField(t("Master-Passwort"), text: $password)
                        .focused($focused)
                        .onSubmit(unlock)
                }
                Button(action: unlock) {
                    Group {
                        if busy { ProgressView().controlSize(.small) }
                        else { Image(systemName: "arrow.right").font(.system(size: 15, weight: .semibold)) }
                    }
                    .frame(width: 44, height: 44)
                    .foregroundStyle(.white)
                    .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(password.isEmpty || busy)
                .opacity(password.isEmpty ? 0.5 : 1)
            }
            .frame(width: 340)
            .modifier(Shake(animatableData: shakes))

            if state.quickUnlockEnabled {
                Button(action: biometric) {
                    Label(t("Mit Touch ID entsperren"), systemImage: "touchid")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(prompting)
            }

            Text(error ?? " ")
                .font(.callout)
                .foregroundStyle(.red)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BrandBackground())
        .toolbar(removing: .title)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .onAppear {
            focused = true
            if state.quickUnlockEnabled, NSApp.isActive { biometric() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Closing the Touch ID dialog activates the app again; don't answer a cancel with the next dialog.
            guard Date().timeIntervalSince(lastPrompt) > 1.5 else { return }
            if state.quickUnlockEnabled, state.phase == .locked { biometric() }
        }
    }

    private func unlock() {
        guard !password.isEmpty, !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                try await state.unlock(password: password)
                password = ""
            } catch {
                self.error = error.localizedDescription
                password = ""
                withAnimation(.linear(duration: 0.4)) { shakes += 1 }
                focused = true
            }
            busy = false
        }
    }

    private func biometric() {
        guard !prompting else { return }
        prompting = true
        error = nil
        Task {
            do {
                try await state.unlockWithQuickUnlock()
            } catch VaultError.keychain {
                error = t("Touch-ID-Schlüssel nicht gefunden – bitte mit Passwort entsperren.")
            } catch VaultError.wrongPassword {
                error = t("Gespeicherter Schlüssel passt nicht mehr – bitte mit Passwort entsperren.")
            } catch {
                focused = true // cancelled or failed: fall back to password
            }
            prompting = false
            lastPrompt = Date()
        }
    }
}
