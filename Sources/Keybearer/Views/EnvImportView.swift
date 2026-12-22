import SwiftUI
import AppKit

/// Imports keys from .env files: pick a file, a folder, or scan the home folder,
/// then review the files (left) and their variables (right), resolve conflicts and import.
struct EnvImportView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    enum Resolution: Hashable { case create, replace }

    struct Candidate: Identifiable {
        let id = UUID()
        let file: URL
        let variable: EnvImporter.Variable
        let likelySecret: Bool
        var include: Bool
        var title: String
        var subtitle: String
        var envName: String
        var serviceID: String?
        var guess: Service?
        var resolution: Resolution = .create
        var service: Service? { ServiceCatalog.service(serviceID) }
        var value: String { variable.value }
    }

    enum Phase: Equatable { case start, scanning, paste, results }

    @State private var phase: Phase = .start
    @State private var candidates: [Candidate] = []
    @State private var files: [URL] = []
    @State private var selectedFile: URL?
    @State private var onlySecrets = true
    @State private var filter = ""
    @State private var revealed: Set<UUID> = []
    @State private var expanded: Set<UUID> = []
    @State private var scanTask: Task<Void, Never>?
    @State private var scannedFolders = 0
    @State private var scanPath = ""
    @State private var scanRoot = ""
    @State private var pastedText = ""
    static let pastedURL = URL(string: "keybearer-paste:///Eingef%C3%BCgter%20Text")!
    static func isPasted(_ u: URL) -> Bool { u.scheme == "keybearer-paste" }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch phase {
            case .start: startView
            case .scanning: scanningView
            case .paste: pasteView
            case .results: resultsView
            }
            Divider()
            footer
        }
        .frame(width: 900, height: 620)
        .onDisappear { scanTask?.cancel() }
        .task {
            if let text = state.envImportText { // several keys pasted with ⌘V
                state.envImportText = nil
                pastedText = text
                loadPasted()
                return
            }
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
                Text(t("Keys importieren")).font(.headline)
                Text(t("Alles passiert lokal auf diesem Mac, ohne Internet und ohne KI. Nichts wird verändert."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if phase == .results || phase == .paste {
                Button(phase == .paste ? t("Zurück") : t("Neue Suche")) { reset() }
            }
        }
        .padding(16)
    }

    private var footer: some View {
        let conflicts = conflictCount
        return HStack(spacing: 10) {
            if phase == .results {
                Toggle(t("Nur mögliche Keys anzeigen"), isOn: $onlySecrets)
                    .toggleStyle(.checkbox)
                Text(t("%d von %d ausgewählt", selectedCount, candidates.count))
                    .font(.callout).foregroundStyle(.secondary)
                if conflicts > 0 {
                    Label(t("%d Konflikte", conflicts), systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange)
                        .help(t("Gleicher Name oder gleiche Variable wie ein bestehender Eintrag. Siehe Hinweise an den Keys."))
                }
            }
            Spacer()
            Button(t("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
            if phase == .results {
                Button(t("%d importieren", importCount)) { importSelected() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(importCount == 0)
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
            sourceButton(symbol: "text.alignleft", title: t("Text einfügen …"),
                         detail: t("Mehrere Keys einfügen: als NAME=wert oder einfach untereinander, ein Key pro Zeile.")) {
                pastedText = ""
                phase = .paste
            }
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
        .padding(.horizontal, 100)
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

    // MARK: Paste

    private var pasteView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t("Keys einfügen")).font(.headline)
            Text(t("Ein Key pro Zeile. Erlaubt sind NAME=wert, Name: wert, „OpenAI sk-…“ oder nur der Key. Dienste werden am Format oder am Namen erkannt."))
                .font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $pastedText)
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
            HStack {
                let n = EnvImporter.parseFreeText(pastedText).count
                Text(n == 0 ? t("Noch keine Keys erkannt.") : t("%d Keys erkannt", n))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(t("Weiter")) { loadPasted() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(n == 0)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    // MARK: Results (two columns)

    private var resultsView: some View {
        Group {
            if files.isEmpty {
                emptyState(t("Keine .env-Dateien gefunden."))
            } else {
                let ctx = Context(self)
                HStack(spacing: 0) {
                    fileColumn
                        .frame(width: 290)
                    Divider()
                    keyColumn(ctx)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    // Left: files

    private var fileColumn: some View {
        VStack(spacing: 0) {
            HStack {
                Text(t("%d Dateien", files.count)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button(t("Alle Keys auswählen")) { setAll(true) }
                    Button(t("Nichts auswählen")) { setAll(false) }
                } label: { Image(systemName: "checklist") }
                    .menuStyle(.borderlessButton).fixedSize()
                    .help(t("Auswahl"))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            List(selection: $selectedFile) {
                ForEach(files, id: \.self) { file in
                    fileRow(file).tag(file)
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func fileRow(_ file: URL) -> some View {
        let all = indices(in: file, applyFilters: false)
        let shown = indices(in: file, applyFilters: true)
        let picked = all.filter { candidates[$0].include }.count
        let shownPicked = shown.filter { candidates[$0].include }.count
        return HStack(spacing: 8) {
            triStateBox(picked == 0 ? .off : shownPicked == shown.count ? .on : .mixed) {
                let on = shownPicked < shown.count
                for i in (on ? shown : all) { candidates[i].include = on }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.isPasted(file) ? t("Eingefügter Text") : EnvImporter.projectName(of: file))
                    .font(.body.weight(.medium)).lineLimit(1)
                if !Self.isPasted(file) {
                    Text(file.lastPathComponent + " · " + displayPath(file))
                        .font(.caption2.monospaced()).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 4)
            Text("\(picked)/\(shown.count)")
                .font(.caption.monospacedDigit()).foregroundStyle(picked > 0 ? .primary : .tertiary)
        }
        .padding(.vertical, 3)
        .opacity(shown.isEmpty ? 0.5 : 1)
        .help(file.path(percentEncoded: false))
    }

    enum BoxState { case on, off, mixed }

    private func triStateBox(_ s: BoxState, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: s == .on ? "checkmark.square.fill" : s == .mixed ? "minus.square.fill" : "square")
                .font(.system(size: 15))
                .foregroundStyle(s == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.plain)
    }

    // Right: keys of the selected file

    @ViewBuilder
    private func keyColumn(_ ctx: Context) -> some View {
        if let file = selectedFile {
            let rows = indices(in: file, applyFilters: true)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.isPasted(file) ? t("Eingefügter Text") : EnvImporter.projectName(of: file)).font(.headline)
                        if !Self.isPasted(file) {
                            Text(file.path(percentEncoded: false)).font(.caption.monospaced()).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        }
                    }
                    Spacer()
                    TextField(t("Filtern"), text: $filter)
                        .textFieldStyle(.roundedBorder).frame(width: 150)
                    if !Self.isPasted(file) {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                        } label: { Image(systemName: "folder") }
                            .buttonStyle(.borderless)
                            .help(t("Im Finder zeigen"))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                Divider()
                if rows.isEmpty {
                    emptyState(onlySecrets
                               ? t("In dieser Datei sieht nichts nach einem Key aus. Schalte „Nur mögliche Keys anzeigen“ aus, um alle Variablen zu sehen.")
                               : t("Keine Variablen."))
                } else {
                    List {
                        ForEach(rows, id: \.self) { i in
                            if candidates.indices.contains(i) { row(binding(at: i), ctx) }
                        }
                    }
                    .listStyle(.inset)
                }
            }
        } else {
            emptyState(t("Wähle links eine Datei."))
        }
    }

    /// Index-safe: a focused text field may still read its binding after "New search" emptied the list.
    private func binding(at i: Int) -> Binding<Candidate> {
        let current = candidates[i]
        return Binding(
            get: { candidates.indices.contains(i) && candidates[i].id == current.id ? candidates[i] : current },
            set: { if candidates.indices.contains(i), candidates[i].id == current.id { candidates[i] = $0 } })
    }

    private func emptyState(_ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "tray").font(.system(size: 34)).foregroundStyle(.tertiary)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ c: Binding<Candidate>, _ ctx: Context) -> some View {
        let item = c.wrappedValue
        let isOpen = expanded.contains(item.id)
        let envMatch = ctx.byEnv[item.envName.uppercased()].flatMap { $0.primarySecret?.value == item.value ? nil : $0 }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: c.include).toggleStyle(.checkbox).labelsHidden()
                ServiceTile(service: item.service, title: item.title, kind: .apiKey,
                            favicon: item.serviceID.flatMap { state.favicons[$0] }, size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title.isEmpty ? item.variable.name : item.title)
                        .font(.body.weight(.medium)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(item.variable.name).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text("=").font(.caption).foregroundStyle(.tertiary)
                        Text(revealed.contains(item.id) ? item.value : masked(item.value))
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    badges(item, ctx, envMatch: envMatch)
                    if item.serviceID == nil, let g = item.guess {
                        Button {
                            c.wrappedValue.serviceID = g.id
                            c.wrappedValue.subtitle = g.name
                        } label: {
                            Label(t("Vermutlich %@ – übernehmen", g.name), systemImage: "questionmark.circle")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.plain).foregroundStyle(.tint)
                    }
                }
                Spacer(minLength: 8)
                HoverIconButton(symbol: revealed.contains(item.id) ? "eye.slash" : "eye",
                                help: revealed.contains(item.id) ? t("Verbergen") : t("Anzeigen")) {
                    if revealed.contains(item.id) { revealed.remove(item.id) } else { revealed.insert(item.id) }
                }
                HoverIconButton(symbol: isOpen ? "chevron.up" : "pencil", help: t("Bearbeiten")) {
                    if isOpen { expanded.remove(item.id) } else { expanded.insert(item.id) }
                }
            }
            if let existing = envMatch, item.include {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.branch").foregroundStyle(.orange)
                    Text(t("„%@“ hat schon einen anderen Wert für %@.", existing.title, item.envName))
                        .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Picker("", selection: c.resolution) {
                        Text(t("Neu anlegen")).tag(Resolution.create)
                        Text(t("Dort ersetzen")).tag(Resolution.replace)
                    }
                    .labelsHidden().pickerStyle(.menu).fixedSize()
                }
                .font(.callout)
                .padding(.leading, 66)
            }
            if isOpen {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow {
                        Text(t("Name")).foregroundStyle(.secondary)
                        BoxedField(placeholder: t("Name"), text: c.title)
                    }
                    GridRow {
                        Text(t("Dienst / App")).foregroundStyle(.secondary)
                        ServiceField(text: c.subtitle, serviceID: c.serviceID,
                                     placeholder: t("z. B. OpenAI, Stripe, Mapbox")) { _ in }
                    }
                    GridRow {
                        Text(t("Umgebungsvariable")).foregroundStyle(.secondary)
                        BoxedField(placeholder: "MY_API_KEY", text: c.envName, monospaced: true)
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
    private func badges(_ c: Candidate, _ ctx: Context, envMatch: Entry?) -> some View {
        let others = (ctx.byValue[c.value] ?? []).filter { candidates[$0].id != c.id }
        let otherFiles = Array(Set(others.map { EnvImporter.projectName(of: candidates[$0].file) })).sorted()
        let tags: [(String, Color)] = [
            ctx.vaultValue[c.value].map { (t("Schon im Tresor: %@", $0), .green) },
            otherFiles.isEmpty ? nil : (t("Auch in: %@", otherFiles.joined(separator: ", ")), .orange),
            envMatch != nil && !c.include ? (t("Variable schon vorhanden"), .orange) : nil,
            c.include && ctx.titleTaken(c) ? (t("Name schon vergeben"), .red) : nil,
            ServiceCatalog.environment(of: c.value).map { ($0, .blue) },
            c.likelySecret ? nil : (t("Kein Key?"), .gray),
        ].compactMap { $0 }
        if !tags.isEmpty {
            HStack(spacing: 4) {
                ForEach(tags, id: \.0) { badge($0.0, $0.1) }
            }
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

    // MARK: Conflict context

    /// Lookups computed once per render: existing vault entries, duplicate values, used names.
    struct Context {
        var vaultValue: [String: String] = [:]   // secret value → vault entry title
        var byEnv: [String: Entry] = [:]          // env name → vault entry
        var byValue: [String: [Int]] = [:]        // value → candidate indices
        var vaultTitles: Set<String> = []
        var selectedTitles: [String: Set<String>] = [:]  // title → values of selected candidates

        @MainActor init(_ v: EnvImportView) {
            for e in v.state.entries {
                vaultTitles.insert(e.title.lowercased())
                for f in e.fields where f.isSecret && !f.value.isEmpty { vaultValue[f.value] = e.title }
                if !e.envName.isEmpty { byEnv[e.envName.uppercased()] = e }
            }
            for (i, c) in v.candidates.enumerated() {
                byValue[c.value, default: []].append(i)
                if c.include { selectedTitles[c.title.lowercased(), default: []].insert(c.value) }
            }
        }

        /// Name used by a vault entry, or by another selected key with a different value.
        func titleTaken(_ c: Candidate) -> Bool {
            let key = c.title.lowercased()
            if vaultTitles.contains(key) && c.resolution == .create { return true }
            return (selectedTitles[key]?.subtracting([c.value]).isEmpty == false)
        }
    }

    // MARK: Derived

    private func indices(in file: URL, applyFilters: Bool) -> [Int] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        return candidates.indices.filter { i in
            let c = candidates[i]
            guard c.file == file else { return false }
            guard applyFilters else { return true }
            if onlySecrets && !c.likelySecret && !c.include { return false }
            if !q.isEmpty && !(c.variable.name.localizedCaseInsensitiveContains(q) || c.title.localizedCaseInsensitiveContains(q)) { return false }
            return true
        }
    }

    private var selectedCount: Int { candidates.filter(\.include).count }
    /// Selected keys counted once per value (duplicates across files are merged).
    private var importCount: Int { Set(candidates.filter(\.include).map(\.value)).count }

    private var conflictCount: Int {
        let ctx = Context(self)
        return candidates.filter { c in
            guard c.include else { return false }
            let env = ctx.byEnv[c.envName.uppercased()].map { $0.primarySecret?.value != c.value } ?? false
            return env || ctx.titleTaken(c)
        }.count
    }

    private func setAll(_ on: Bool) {
        // Off by default: already in the vault, or a later copy of a value seen in an earlier file.
        var seen = Set(state.entries.flatMap { $0.fields.filter(\.isSecret).map(\.value) })
        for i in candidates.indices {
            let isNew = seen.insert(candidates[i].value).inserted
            candidates[i].include = on && candidates[i].likelySecret && isNew
        }
    }

    private func masked(_ v: String) -> String {
        guard v.count > 8 else { return String(repeating: "•", count: max(v.count, 4)) }
        return String(v.prefix(4)) + String(repeating: "•", count: 8) + String(v.suffix(3))
    }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        let p = url.deletingLastPathComponent().path(percentEncoded: false)
        return p.hasPrefix(home) ? "~/" + p.dropFirst(home.count).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : p
    }

    /// "OPENAI_API_KEY" with OpenAI → "OpenAI – shop"; "SHOP_GITHUB_CLIENT_ID" → "Shop Github Client Id – shop".
    static func title(for v: EnvImporter.Variable, service: Service?, file: URL) -> String {
        let base: String
        if let service, service.env.contains(v.name.uppercased()) { base = service.name } else { base = EnvImporter.prettify(v.name) }
        return isPasted(file) ? base : "\(base) – \(EnvImporter.projectName(of: file))"
    }

    // MARK: Actions

    private func reset() {
        scanTask?.cancel()
        candidates = []; files = []; revealed = []; expanded = []; selectedFile = nil; filter = ""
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
            let scan = Task.detached(priority: .userInitiated) {
                EnvImporter.scan(root) { count, path in
                    Task { @MainActor in
                        scannedFolders = count
                        if !path.isEmpty { scanPath = path }
                    }
                }
            }
            // A detached task doesn't inherit the cancellation: without this "Stop search" would do nothing.
            let found = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
            guard !Task.isCancelled else { phase = .start; return }
            load(found)
        }
    }

    /// Reads all files and builds the review list. Values only live in memory.
    private func load(_ urls: [URL]) {
        show(urls.compactMap(EnvImporter.read))
    }

    private func loadPasted() {
        let vars = EnvImporter.parseFreeText(pastedText)
        guard !vars.isEmpty else { return }
        show([EnvImporter.FoundFile(url: Self.pastedURL, variables: vars)])
    }

    private func show(_ parsed: [EnvImporter.FoundFile]) {
        var list: [Candidate] = []
        for file in parsed {
            for v in file.variables where !v.value.isEmpty {
                let id = ServiceCatalog.identify(secret: v.value, envName: v.name)
                let service = id.service
                // Pasted keys are always meant to be imported, even when nothing says "secret".
                let secret = EnvImporter.looksLikeSecret(v) || Self.isPasted(file.url)
                list.append(Candidate(file: file.url, variable: v, likelySecret: secret,
                                      include: false, title: Self.title(for: v, service: service ?? id.guess, file: file.url),
                                      subtitle: service?.name ?? (Self.isPasted(file.url) ? "" : EnvImporter.projectName(of: file.url)),
                                      envName: v.name, serviceID: service?.id, guess: id.guess))
            }
        }
        files = parsed.map(\.url)
        candidates = list
        setAll(true)
        // Start with the first file that has something to import.
        selectedFile = files.first { f in candidates.contains { $0.file == f && $0.include } } ?? files.first
        phase = .results
    }

    private func importSelected() {
        // Same value selected in several files → one entry that lists every source.
        var groups: [String: [Candidate]] = [:]
        var order: [String] = []
        for c in candidates where c.include {
            if groups[c.value] == nil { order.append(c.value) }
            groups[c.value, default: []].append(c)
        }
        let ctx = Context(self)
        var taken = ctx.vaultTitles
        var created: [Entry] = []
        var replaced: [Entry] = []
        var replacedIDs: Set<UUID> = []
        for value in order {
            guard let group = groups[value], let c = group.first else { continue }
            let sources = group.map { Self.isPasted($0.file) ? t("Aus eingefügtem Text importiert") : t("Importiert aus %@ (Zeile %d)", $0.file.path(percentEncoded: false), $0.variable.line) }
                .joined(separator: "\n")
            // Two different values can't replace the same entry; the second one becomes a new entry.
            if c.resolution == .replace, var existing = ctx.byEnv[c.envName.uppercased()],
               let secretID = existing.primarySecret?.id,
               let idx = existing.fields.firstIndex(where: { $0.id == secretID }),
               replacedIDs.insert(existing.id).inserted {
                existing.fields[idx].value = value
                existing.expires = nil // belonged to the old key
                existing.updated = Date()
                existing.notes = [existing.notes, sources].filter { !$0.isEmpty }.joined(separator: "\n")
                replaced.append(existing)
                continue
            }
            var title = c.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = c.variable.name }
            if taken.contains(title.lowercased()) {
                var n = 2
                while taken.contains("\(title) \(n)".lowercased()) { n += 1 }
                title = "\(title) \(n)"
            }
            taken.insert(title.lowercased())
            var e = Entry.new(.apiKey)
            e.title = title
            e.fields[0].value = value
            e.serviceID = c.serviceID
            e.subtitle = c.subtitle
            e.envName = c.envName.trimmingCharacters(in: .whitespaces)
            e.notes = sources
            created.append(e)
        }
        state.importEntries(created, replaced: replaced)
        dismiss()
    }
}


/// Text field that visibly reads as editable: filled box, border, accent ring on focus.
private struct BoxedField: View {
    let placeholder: String
    @Binding var text: String
    var monospaced = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(monospaced ? .body.monospaced() : .body)
                .focused($focused)
            Image(systemName: "pencil")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .strokeBorder(focused ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.2)))
    }
}
