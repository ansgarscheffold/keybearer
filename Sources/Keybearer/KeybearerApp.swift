import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Before the first window, so the Dock icon doesn't flash up in menu-bar-only mode.
        if UserDefaults.standard.bool(forKey: "menuBarOnly") { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Clipboard.clearPending() // the clear timer dies with the app
    }
}

@main
struct KeybearerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state = AppState()
    @State private var loc = Loc.shared

    var body: some Scene {
        Window("Keybearer", id: "main") {
            RootView()
                .environment(state)
                .environment(\.locale, loc.locale)
                .frame(minWidth: 780, minHeight: 540)
                .tint(.brand)
        }
        .defaultSize(width: 1000, height: 660)
        // Always create the window at launch. Otherwise macOS restores "closed" after closing it and
        // quitting: no window, and no way to open one, because RootView hands `openWindow` to the menu bar.
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.presented)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appInfo) { AboutCommand() }
            CommandGroup(replacing: .newItem) {
                Button(t("Neuer API-Key")) { state.newEntry(.apiKey) }
                    .keyboardShortcut("n")
                Button(t("Neuer Server")) { state.newEntry(.server) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button(t("Keys aus .env importieren …")) {
                    StatusBarController.shared.showMainIfClosed()
                    state.envImportOpen = true
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(!state.isUnlocked)
                Button(t("Keys als .env exportieren …")) {
                    StatusBarController.shared.showMainIfClosed()
                    state.envExportOpen = true
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!state.isUnlocked)
                Button(t("Server aus Hatch importieren …")) { state.importFromHatch() }
                    .disabled(!state.isUnlocked)
            }
            CommandGroup(after: .textEditing) {
                Button(t("Suchen")) {
                    StatusBarController.shared.showMainIfClosed()
                    state.searchFocusRequests += 1
                }
                .keyboardShortcut("f")
                .disabled(!state.isUnlocked)
            }
            CommandMenu(t("Tresor")) {
                Button(t("Geheimnis kopieren")) { state.copyPrimarySecret() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(state.selectedEntry?.primarySecret == nil)
                Button(t("SSH-Verbindung öffnen")) {
                    if let url = state.selectedEntry?.sshURL { NSWorkspace.shared.open(url) }
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(state.selectedEntry?.sshURL == nil)
                Divider()
                Button(t("Verschlüsselte Sicherung speichern …")) { state.exportBackup() }
                    .disabled(!state.isUnlocked)
                Button(t("Tresor-Datei im Finder zeigen")) {
                    NSWorkspace.shared.activateFileViewerSelecting([VaultStore.fileURL])
                }
                .disabled(!VaultStore.exists)
                Divider()
                Button(t("Sperren")) { state.lock() }
                    .keyboardShortcut("l")
                    .disabled(!state.isUnlocked)
            }
        }

        Window(t("Über Keybearer"), id: "about") {
            AboutView()
                .environment(\.locale, loc.locale)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)

        Settings {
            SettingsView()
                .environment(state)
                .environment(\.locale, loc.locale)
                .tint(.brand)
        }
    }
}

struct AboutCommand: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(t("Über Keybearer")) {
            openWindow(id: "about")
            NSApp.activate()
        }
    }
}

struct RootView: View {
    @MainActor static var launched = false
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var state = state
        ZStack {
            switch state.phase {
            case .onboarding: OnboardingView().transition(.opacity)
            case .locked: LockView().transition(.opacity.combined(with: .scale(scale: 1.02)))
            case .unlocked: MainView().transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: state.phase)
        .toastOverlay()
        .deleteConfirmation(for: $state.pendingDelete) { state.delete($0) }
        .onAppear {
            if !RootView.launched {
                RootView.launched = true
                if state.menuBarOnly {
                    state.applyActivationPolicy()
                    // Start silently in the menu bar, unless the vault still has to be set up.
                    if state.phase != .onboarding {
                        DispatchQueue.main.async {
                            NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.close()
                        }
                    }
                }
            }
            StatusBarController.shared.openWindow = openWindow
            StatusBarController.shared.openSettings = openSettings
        }
    }
}

private struct ToastOverlay: ViewModifier {
    @Environment(AppState.self) private var state

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast = state.toast {
                Label {
                    Text(toast)
                } icon: {
                    Image(systemName: state.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(state.toastIsError ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.quaternary))
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

extension View {
    /// Short feedback at the bottom of a window ("Key copied").
    func toastOverlay() -> some View { modifier(ToastOverlay()) }

    /// Modal "Are you sure?" alert before deleting an entry.
    func deleteConfirmation(for entry: Binding<Entry?>, onDelete: @escaping (Entry) -> Void) -> some View {
        alert(
            t("„%@“ löschen?", entry.wrappedValue?.title ?? ""),
            isPresented: Binding(get: { entry.wrappedValue != nil }, set: { if !$0 { entry.wrappedValue = nil } }),
            presenting: entry.wrappedValue
        ) { e in
            Button(t("Löschen"), role: .destructive) { onDelete(e) }
            Button(t("Abbrechen"), role: .cancel) {}
        } message: { _ in
            Text(t("Bist du sicher? Der Eintrag wird endgültig gelöscht und kann nicht wiederhergestellt werden."))
        }
    }
}
