import SwiftUI

struct EntryDetailView: View {
    @Environment(AppState.self) private var state
    let entry: Entry

    private var visibleFields: [EntryField] { entry.fields.filter { !$0.value.isEmpty } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if let service = entry.service {
                    HStack(spacing: 10) {
                        if let docs = service.docsURL {
                            Link(destination: docs) { Label(t("Doku"), systemImage: "book") }
                        }
                        if let keys = service.keysURL {
                            Link(destination: keys) { Label(t("Keys verwalten"), systemImage: "key.viewfinder") }
                        }
                        Spacer()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if !visibleFields.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleFields.enumerated()), id: \.element.id) { index, field in
                            if index > 0 { Divider().padding(.leading, 16) }
                            FieldRow(field: field)
                        }
                    }
                    .card()
                }

                if entry.sshCommand != nil || entry.envExport != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            sectionLabel(t("Terminal"))
                            Spacer()
                            if let url = entry.sshURL {
                                Link(destination: url) { Label(t("Verbinden"), systemImage: "terminal") }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .help(t("SSH-Verbindung öffnen"))
                            }
                        }
                        VStack(spacing: 0) {
                            if let ssh = entry.sshCommand {
                                FieldRow(field: EntryField(label: t("SSH-Befehl"), value: ssh, isSecret: false), monospaced: true)
                            }
                            if let export = entry.envExport {
                                FieldRow(field: EntryField(label: t("Als Umgebungsvariable"), value: export, isSecret: true))
                            }
                        }
                        .card()
                    }
                }

                if !entry.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel(t("Notizen"))
                        Text(entry.notes)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .card()
                    }
                }

                Text(t("Erstellt %@ · Geändert %@", entry.created.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Loc.shared.locale)), entry.updated.formatted(Date.RelativeFormatStyle(presentation: .named).locale(Loc.shared.locale))))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                if let expires = entry.expires {
                    Text(t("Gültig bis %@", expires.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(Loc.shared.locale))))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, -14)
                }
            }
            .padding(28)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            EntryIcon(entry: entry, size: 58)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.title)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .lineLimit(2)
                HStack(spacing: 8) {
                    KindBadge(kind: entry.kind)
                    if let subtitle = entry.distinctSubtitle {
                        Text(subtitle).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let service = entry.service, let url = service.websiteURL {
                        Link(service.domain, destination: url)
                            .lineLimit(1)
                            .help(t("Website öffnen"))
                    }
                    if let warning = entry.expiryWarning {
                        let color: Color = entry.expiry() == .expired ? .red : .orange
                        Label(warning, systemImage: "clock.badge.exclamationmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(color)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(color.opacity(0.14), in: Capsule())
                            .fixedSize()
                    }
                }
            }
            Spacer()
            HoverIconButton(symbol: entry.favorite ? "star.fill" : "star", help: t("Favorit")) {
                state.toggleFavorite(entry)
            }
            .foregroundStyle(entry.favorite ? .yellow : .secondary)
            Button(t("Bearbeiten")) { state.editing = entry }
                .keyboardShortcut("e")
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }
}

/// One value row. Click anywhere to copy; eye button to reveal secrets.
struct FieldRow: View {
    @Environment(AppState.self) private var state
    let field: EntryField
    var monospaced = false
    @State private var revealed = false
    @State private var hover = false
    @State private var copied = false

    private var display: String {
        field.isSecret && !revealed ? String(repeating: "•", count: min(max(field.value.count, 8), 28)) : field.value
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(field.displayLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(display)
                    .font(.system(.body, design: field.isSecret || monospaced ? .monospaced : .default))
                    .lineLimit(revealed ? nil : 1)
                    .truncationMode(.middle)
                    .foregroundStyle(.primary)
            }
            Spacer(minLength: 8)
            if hover && !copied {
                Text(t("Klicken zum Kopieren")).font(.caption).foregroundStyle(.tertiary)
                    .frame(height: 28)
            }
            if field.isSecret {
                HoverIconButton(symbol: revealed ? "eye.slash" : "eye", help: revealed ? t("Verbergen") : t("Anzeigen")) {
                    revealed.toggle()
                }
            }
            HoverIconButton(symbol: copied ? "checkmark" : "doc.on.doc", help: t("Kopieren"), action: copy)
                .foregroundStyle(copied ? .green : .secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(Color.primary.opacity(hover ? 0.035 : 0))
        .contentShape(Rectangle())
        .onTapGesture(perform: copy)
        .onHover { hover = $0 }
        .animation(.snappy(duration: 0.2), value: hover)
    }

    private func copy() {
        state.copy(field.value, label: field.displayLabel)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}
