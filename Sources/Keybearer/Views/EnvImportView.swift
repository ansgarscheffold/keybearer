import SwiftUI
import AppKit

/// Imports keys from .env files: pick a file, a folder, or scan the home folder,
/// then review every file and every variable, edit names and choose what to keep.
struct EnvImportView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    struct Candidate: Identifiable {
        let id = UUID()
        let file: URL
        let variable: EnvImporter.Variable
        let likelySecret: Bool
        let existingTitle: String?     // already in the vault under this name
        let duplicateInScan: Bool      // same value seen earlier in this scan
        var include: Bool
        var title: String
        var subtitle: String
        var envName: String
        var serviceID: String?
        var service: Service? { ServiceCatalog.service(serviceID) }
    }

    enum Phase: Equatable { case start, scanning, results }

    @State private var phase: Phase = .start
    @State private var candidates: [Candidate] = []
    @State private var files: [URL] = []
    @State private var onlySecrets = true
    @State private var revealed: Set<UUID> = []
    @State private var expanded: Set<UUID> = []
    @State private var scanTask: Task<Void, Never>?
    @State private var scannedFolders = 0
    @State private var scanPath = ""
    @State private var scanRoot = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch phase {
            case .start: startView
            case .scanning: scanningView
            case .results: resultsView
            }
            Divider()
            footer
        }
        .frame(width: 760, height: 600)
        .onDisappear { scanTask?.cancel() }
        .task {
            if VaultStore.isDemo, let dir = ProcessInfo.processInfo.environment["KEYBEARER_DEMO_ENV_DIR"] {
                startScan(URL(fileURLWithPath: dir))
            }
        }
    }

    // MARK: Header / footer

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(t("Keys aus .env-Dateien importieren")).font(.headline)
                Text(t("Alles passiert lokal auf diesem Mac, ohne Internet und ohne KI. Nichts wird verändert."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if phase == .results {
                Button(t("Neue Suche")) { reset() }
            }
        }
        .padding(16)
    }

    private var footer: some View {
        HStack {
            if phase == .results {
                Toggle(t("Nur mögliche Keys anzeigen"), isOn: $onlySecrets)
                    .toggleStyle(.checkbox)
                Text(t("%d von %d ausgewählt", selectedCount, candidates.count))
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.leading, 8)
            }
            Spacer()
            Button(t("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
            if phase == .results {
                Button(t("%d importieren", selectedCount)) { importSelected() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedCount == 0)
            }
        }
        .padding(14)
    }

    // MARK: Start

    private var startView: some View {
        VStack(spacing: 14) {
            Spacer()
            sourceButton(symbol: "doc", title: t("Datei auswählen …"),
                         detail: t("Eine oder mehrere .env-Dateien direkt öffnen.")) { pickFiles() }
            sourceButton(symbol: "folder", title: t("Ordner durchsuchen …"),
                         detail: t("Einen Projektordner samt Unterordnern nach .env-Dateien durchsuchen.")) { pickFolder() }
            sourceButton(symbol: "house", title: t("Home-Ordner durchsuchen"),
                         detail: t("Deinen ganzen Benutzerordner durchsuchen. Kann eine Weile dauern; macOS fragt eventuell nach Zugriff auf Dokumente oder Schreibtisch.")) {
                startScan(FileManager.default.homeDirectoryForCurrentUser)
            }
            Spacer()
            Text(t("Übersprungen werden u. a. node_modules, .git, Library und Vorlagen wie .env.example."))
                .font(.caption).foregroundStyle(.secondary)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sourceButton(symbol: String, title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 20))
                    .frame(width: 36)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Scanning

    private var scanningView: some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView()
            Text(t("Durchsuche %@ …", scanRoot)).font(.headline)
            Text(t("%d Ordner geprüft", scannedFolders)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Text(scanPath).font(.caption.monospaced()).foregroundStyle(.tertiary)
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 560)
            Button(t("Suche abbrechen")) { scanTask?.cancel() }
                .padding(.top, 6)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Results

    private var resultsView: some View {
        Group {
            if files.isEmpty {
                emptyState(t("Keine .env-Dateien gefunden."))
            } else if visibleFiles.isEmpty {
                emptyState(t("In den gefundenen Dateien sieht nichts nach einem Key aus. Schalte „Nur mögliche Keys anzeigen“ aus, um alle Variablen zu sehen."))
            } else {
                List {
                    Section {
                        Text(t("%d Dateien gefunden", files.count) + (hiddenCount > 0 ? " · " + t("%d Variablen ausgeblendet", hiddenCount) : ""))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(visibleFiles, id: \.self) { file in
                        Section {
                            ForEach(indices(in: file), id: \.self) { i in
                                row($candidates[i])
                            }
                        } header: {
                            fileHeader(file)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func emptyState(_ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "tray").font(.system(size: 34)).foregroundStyle(.tertiary)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func fileHeader(_ file: URL) -> some View {
        let idx = indices(in: file)
        let allOn = idx.allSatisfy { candidates[$0].include }
        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { allOn && !idx.isEmpty },
                set: { on in for i in idx { candidates[i].include = on } }))
                .toggleStyle(.checkbox).labelsHidden()
            Image(systemName: "doc.text").foregroundStyle(.secondary)
            Text(EnvImporter.projectName(of: file)).font(.headline)
            Text(displayPath(file)).font(.caption.monospaced()).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.borderless)
                .help(t("Im Finder zeigen"))
        }
        .padding(.vertical, 4)
    }

    private func row(_ c: Binding<Candidate>) -> some View {
        let item = c.wrappedValue
        let isOpen = expanded.contains(item.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: c.include).toggleStyle(.checkbox).labelsHidden()
                ServiceTile(service: item.service, title: item.title, kind: .apiKey,
                            favicon: item.serviceID.flatMap { state.favicons[$0] }, size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.title.isEmpty ? item.variable.name : item.title)
                            .font(.body.weight(.medium)).lineLimit(1)
                        badges(item)
                    }
                    HStack(spacing: 6) {
                        Text(item.variable.name).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text("=").font(.caption).foregroundStyle(.tertiary)
                        Text(revealed.contains(item.id) ? item.variable.value : masked(item.variable.value))
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 8)
                HoverIconButton(symbol: revealed.contains(item.id) ? "eye.slash" : "eye",
                                help: revealed.contains(item.id) ? t("Verbergen") : t("Anzeigen")) {
                    if revealed.contains(item.id) { revealed.remove(item.id) } else { revealed.insert(item.id) }
                }
                HoverIconButton(symbol: isOpen ? "chevron.up" : "pencil", help: t("Bearbeiten")) {
                    if isOpen { expanded.remove(item.id) } else { expanded.insert(item.id); c.wrappedValue.include = true }
                }
            }
            if isOpen {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow {
                        Text(t("Name")).foregroundStyle(.secondary)
                        TextField(t("Name"), text: c.title)
                    }
                    GridRow {
                        Text(t("Dienst / App")).foregroundStyle(.secondary)
                        ServiceField(text: c.subtitle, serviceID: c.serviceID,
                                     placeholder: t("z. B. OpenAI, Stripe, Mapbox")) { picked in
                            let old = c.wrappedValue
                            if old.title.isEmpty || old.title.hasSuffix(" – \(EnvImporter.projectName(of: old.file))") {
                                c.wrappedValue.title = "\(picked.name) – \(EnvImporter.projectName(of: old.file))"
                            }
                        }
                    }
                    GridRow {
                        Text(t("Umgebungsvariable")).foregroundStyle(.secondary)
                        TextField("MY_API_KEY", text: c.envName).font(.body.monospaced())
                    }
                }
                .font(.callout)
                .padding(.leading, 66)
                .padding(.bottom, 4)
            }
        }
        .padding(.vertical, 3)
        .opacity(item.include ? 1 : 0.6)
    }

    @ViewBuilder
    private func badges(_ c: Candidate) -> some View {
        if let existing = c.existingTitle {
            badge(t("Schon im Tresor: %@", existing), .green)
        } else if c.duplicateInScan {
            badge(t("Doppelt"), .orange)
        }
        if let env = ServiceCatalog.environment(of: c.variable.value) {
            badge(env, .blue)
        }
        if !c.likelySecret {
            badge(t("Kein Key?"), .gray)
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
            .lineLimit(1)
    }

    // MARK: Derived

    private var visibleFiles: [URL] { files.filter { !indices(in: $0).isEmpty } }

    private func indices(in file: URL) -> [Int] {
        candidates.indices.filter { candidates[$0].file == file && (!onlySecrets || candidates[$0].likelySecret || candidates[$0].include) }
    }

    private var selectedCount: Int { candidates.filter(\.include).count }
    private var hiddenCount: Int { onlySecrets ? candidates.filter { !$0.likelySecret && !$0.include }.count : 0 }

    private func masked(_ v: String) -> String {
        guard v.count > 8 else { return String(repeating: "•", count: max(v.count, 4)) }
        return String(v.prefix(4)) + String(repeating: "•", count: 8) + String(v.suffix(3))
    }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        let p = url.deletingLastPathComponent().path(percentEncoded: false)
        return p.hasPrefix(home) ? "~/" + p.dropFirst(home.count).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : p
    }

    static func title(for v: EnvImporter.Variable, service: Service?, file: URL) -> String {
        "\(service?.name ?? EnvImporter.prettify(v.name)) – \(EnvImporter.projectName(of: file))"
    }

    // MARK: Actions

    private func reset() {
        scanTask?.cancel()
        candidates = []; files = []; revealed = []; expanded = []
        phase = .start
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.showsHiddenFiles = true
        panel.title = t(".env-Datei auswählen")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        load(panel.urls)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = t("Ordner durchsuchen")
        panel.prompt = t("Durchsuchen")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        startScan(url)
    }

    private func startScan(_ root: URL) {
        scanRoot = root.lastPathComponent
        scannedFolders = 0
        scanPath = ""
        phase = .scanning
        scanTask = Task {
            let found = await Task.detached(priority: .userInitiated) {
                EnvImporter.scan(root) { count, path in
                    Task { @MainActor in
                        scannedFolders = count
                        if !path.isEmpty { scanPath = path }
                    }
                }
            }.value
            guard !Task.isCancelled else { phase = .start; return }
            load(found)
        }
    }

    /// Reads all files and builds the review list. Values only live in memory.
    private func load(_ urls: [URL]) {
        let parsed = urls.compactMap(EnvImporter.read)
        var existing: [String: String] = [:]
        for e in state.entries { for f in e.fields where f.isSecret && !f.value.isEmpty { existing[f.value] = e.title } }
        var seen: Set<String> = []
        var taken = Set(state.entries.map { $0.title.lowercased() })
        var list: [Candidate] = []
        for file in parsed {
            for v in file.variables where !v.value.isEmpty {
                let service = ServiceCatalog.detect(secret: v.value) ?? ServiceCatalog.detect(envName: v.name)
                let likely = EnvImporter.looksLikeSecret(v)
                let existingTitle = existing[v.value]
                let duplicate = seen.contains(v.value)
                seen.insert(v.value)
                var title = Self.title(for: v, service: service, file: file.url)
                if taken.contains(title.lowercased()) {
                    var n = 2
                    while taken.contains("\(title) \(n)".lowercased()) { n += 1 }
                    title = "\(title) \(n)"
                }
                let include = likely && existingTitle == nil && !duplicate
                if include { taken.insert(title.lowercased()) }
                list.append(Candidate(file: file.url, variable: v, likelySecret: likely, existingTitle: existingTitle,
                                      duplicateInScan: duplicate, include: include, title: title,
                                      subtitle: service?.name ?? EnvImporter.projectName(of: file.url),
                                      envName: v.name, serviceID: service?.id))
            }
        }
        files = parsed.map(\.url)
        candidates = list
        phase = .results
    }

    private func importSelected() {
        let entries = candidates.filter(\.include).map { c -> Entry in
            var e = Entry.new(.apiKey)
            e.title = c.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? c.variable.name : c.title
            e.fields[0].value = c.variable.value
            e.serviceID = c.serviceID
            e.subtitle = c.subtitle
            e.envName = c.envName.trimmingCharacters(in: .whitespaces)
            e.notes = t("Importiert aus %@ (Zeile %d)", c.file.path(percentEncoded: false), c.variable.line)
            return e
        }
        state.importEntries(entries)
        dismiss()
    }
}
