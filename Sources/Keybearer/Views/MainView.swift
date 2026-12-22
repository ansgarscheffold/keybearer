import SwiftUI
import AppKit

struct MainView: View {
    @Environment(AppState.self) private var state
    @State private var search = ""
    @State private var filter: Filter = .all
    @FocusState private var searchFocused: Bool

    enum Filter: String, CaseIterable, Identifiable {
        case all, apiKey, server
        var id: String { rawValue }
        var title: String {
            switch self { case .all: t("Alle"); case .apiKey: t("API-Keys"); case .server: t("Server") }
        }
        var kind: EntryKind? {
            switch self { case .all: nil; case .apiKey: .apiKey; case .server: .server }
        }
    }

    private var filtered: [Entry] {
        state.entries.filter { (filter.kind == nil || $0.kind == filter.kind) && $0.matches(search) }
    }

    private var sections: [(title: String, entries: [Entry])] {
        let list = filtered
        var result: [(String, [Entry])] = []
        let favs = list.filter(\.favorite)
        if !favs.isEmpty { result.append((t("Favoriten"), favs)) }
        for kind in EntryKind.allCases {
            let items = list.filter { $0.kind == kind && !$0.favorite }
            if !items.isEmpty { result.append((kind.plural, items)) }
        }
        return result
    }

    var body: some View {
        @Bindable var state = state
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 380)
        } detail: {
            if let entry = state.selectedEntry {
                EntryDetailView(entry: entry)
                    .id(entry.id)
            } else {
                emptyDetail
            }
        }
        .searchable(text: $search, placement: .sidebar, prompt: t("Suchen"))
        .searchFocused($searchFocused)
        .onChange(of: state.searchFocusRequests) { searchFocused = true }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    ForEach(EntryKind.allCases) { kind in
                        Button { state.newEntry(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                    }
                } label: {
                    Label(t("Neu"), systemImage: "plus")
                } primaryAction: {
                    if filter.kind == .server { state.newEntry(.server) } else { state.startQuickAdd() }
                }
                .help(t("Neuer Eintrag (⌘N)"))

                Button { state.lock() } label: {
                    Label(t("Sperren"), systemImage: "lock.fill")
                }
                .help(t("Tresor sperren (⌘L)"))
            }
        }
        .sheet(item: $state.quickAdd) { request in
            QuickAddView(request: request)
        }
        .onPasteCommand(of: [.plainText]) { _ in
            // ⌘V anywhere outside a text field → paste-first add
            if let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty { state.startQuickAdd(prefill: s) }
        }
        .sheet(item: $state.editing) { entry in
            EntryEditor(entry: entry, isNew: state.isNew(entry))
        }
        .sheet(isPresented: $state.envImportOpen) {
            EnvImportView()
        }
        .sheet(isPresented: $state.envExportOpen) {
            EnvExportView()
        }
    }

    private var sidebar: some View {
        @Bindable var state = state
        return VStack(spacing: 0) {
            Picker("Filter", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 8)

            List(selection: $state.selection) {
                ForEach(sections, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.entries) { entry in
                            EntryRow(entry: entry)
                                .tag(entry.id)
                                .contextMenu { contextMenu(for: entry) }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if filtered.isEmpty {
                    if state.entries.isEmpty {
                        ContentUnavailableView {
                            Label(t("Noch leer"), systemImage: "tray")
                        } description: {
                            Text(t("Lege deinen ersten API-Key oder Server an."))
                        } actions: {
                            Button(t("Ersten Eintrag anlegen")) { state.newEntry(.apiKey) }
                                .buttonStyle(.borderedProminent)
                        }
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for entry: Entry) -> some View {
        if let secret = entry.primarySecret {
            Button(t("%@ kopieren", secret.displayLabel)) { state.copy(secret.value, label: secret.displayLabel) }
        }
        if let ssh = entry.sshCommand {
            Button(t("SSH-Befehl kopieren")) { state.copy(ssh, label: t("SSH-Befehl")) }
        }
        if let url = entry.sshURL {
            Button(t("SSH-Verbindung öffnen")) { NSWorkspace.shared.open(url) }
        }
        if let export = entry.envExport {
            Button(t("Als export kopieren")) { state.copy(export, label: t("Umgebungsvariable")) }
        }
        Divider()
        Button(entry.favorite ? t("Aus Favoriten entfernen") : t("Zu Favoriten")) { state.toggleFavorite(entry) }
        Button(t("Bearbeiten …")) { state.editing = entry }
        Button(t("Duplizieren …")) { state.duplicate(entry) }
        Divider()
        Button(t("Löschen …"), role: .destructive) { state.pendingDelete = entry }
    }

    private var emptyDetail: some View {
        VStack(spacing: 14) {
            AppLogo(size: 72).opacity(0.9)
            Text(state.entries.isEmpty ? t("Willkommen in deinem Tresor") : t("Wähle einen Eintrag"))
                .font(.title3.weight(.semibold))
            Text(t("⌘N  API-Key   ·   ⇧⌘N  Server   ·   ⌘L  Sperren"))
                .font(.callout.monospaced())
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EntryRow: View {
    let entry: Entry

    var body: some View {
        HStack(spacing: 10) {
            EntryIcon(entry: entry, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title.isEmpty ? t("Ohne Namen") : entry.title)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(entry.rowSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let warning = entry.expiryWarning {
                Image(systemName: "clock.badge.exclamationmark.fill")
                    .font(.caption)
                    .foregroundStyle(entry.expiry() == .expired ? .red : .orange)
                    .help(warning)
                    .accessibilityLabel(warning)
            }
            if entry.favorite {
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
            }
        }
        .padding(.vertical, 3)
    }
}
