import SwiftUI

/// Picks the keys a project needs and writes them as `.env` lines (clipboard or file).
struct EnvExportView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<UUID> = []
    @State private var filter = ""

    private var available: [Entry] { EnvExporter.exportable(state.entries) }
    private var shown: [Entry] { available.filter { $0.matches(filter) } }
    private var picked: [Entry] { available.filter { selected.contains($0.id) } }

    var body: some View {
        let duplicates = EnvExporter.duplicateNames(picked)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("Keys als .env exportieren")).font(.headline)
                    Text(t("Wähle die Keys, die ein Projekt braucht.")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                TextField(t("Filtern"), text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
            }
            .padding(16)
            Divider()

            if available.isEmpty {
                ContentUnavailableView {
                    Label(t("Keine Variablen."), systemImage: "tray")
                } description: {
                    Text(t("Kein Eintrag hat einen Variablennamen. Trage ihn beim Bearbeiten ein, z. B. OPENAI_API_KEY."))
                }
            } else {
                List(shown) { entry in
                    Toggle(isOn: Binding(
                        get: { selected.contains(entry.id) },
                        set: { if $0 { selected.insert(entry.id) } else { selected.remove(entry.id) } })) {
                        HStack(spacing: 10) {
                            EntryIcon(entry: entry, size: 24)
                            Text(entry.title).lineLimit(1)
                            Spacer()
                            Text(entry.envName)
                                .font(.caption.monospaced())
                                .foregroundStyle(duplicates.contains(entry.envName) && selected.contains(entry.id) ? .orange : .secondary)
                                .lineLimit(1)
                        }
                        .padding(.leading, 4)
                    }
                    .toggleStyle(.checkbox)
                }
                .listStyle(.inset)
            }

            Divider()
            HStack(spacing: 10) {
                Menu(t("Auswahl")) {
                    Button(t("Alle Keys auswählen")) { selected.formUnion(shown.map(\.id)) }
                    Button(t("Nichts auswählen")) { selected = [] }
                }
                .fixedSize()
                if !duplicates.isEmpty {
                    Label(t("Doppelte Variable: %@", duplicates.joined(separator: ", ")), systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange).lineLimit(1)
                }
                Spacer()
                Button(t("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(t("Als .env sichern …")) { if state.saveEnvFile(picked) { dismiss() } }
                    .disabled(picked.isEmpty)
                Button(t("%d Keys kopieren", picked.count)) {
                    state.copy(EnvExporter.render(picked), label: t(".env-Zeilen"))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(picked.isEmpty)
            }
            .padding(14)
        }
        .frame(width: 640, height: 520)
    }
}
