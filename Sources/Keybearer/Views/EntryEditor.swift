import SwiftUI

struct EntryEditor: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State var entry: Entry
    let isNew: Bool
    @State private var pendingDelete: Entry?
    @FocusState private var titleFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                EntryIcon(entry: entry, size: 34)
                Text(isNew ? t("Neuer %@", entry.kind.title) : t("Bearbeiten"))
                    .font(.title3.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if isNew {
                        Picker("Typ", selection: kindBinding) {
                            ForEach(EntryKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    if entry.kind == .apiKey {
                        labeled(t("Dienst")) {
                            ServiceField(text: $entry.subtitle, serviceID: $entry.serviceID,
                                         placeholder: entry.kind.subtitlePlaceholder) { picked in
                                if entry.envName.isEmpty { entry.envName = picked.env.first ?? "" }
                            }
                        }
                        nameField
                        labeled(t("Variablenname (optional)")) {
                            TextField(entry.service?.env.first ?? "MY_API_KEY", text: $entry.envName)
                                .font(.body.monospaced())
                        }
                    } else {
                        nameField
                        labeled(entry.kind.subtitleLabel) {
                            TextField(entry.kind.subtitlePlaceholder, text: $entry.subtitle)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        caption(t("Felder"))
                        ForEach($entry.fields) { $field in
                            EditableFieldRow(field: $field) {
                                entry.fields.removeAll { $0.id == field.id }
                            }
                        }
                        Menu {
                            Button(t("Textfeld")) { addField(secret: false) }
                            Button(t("Geheimes Feld")) { addField(secret: true) }
                        } label: {
                            Label(t("Feld hinzufügen"), systemImage: "plus.circle.fill")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .padding(.top, 2)
                    }

                    HStack(spacing: 10) {
                        Toggle(t("Läuft ab am"), isOn: Binding(
                            get: { entry.expires != nil },
                            set: { entry.expires = $0 ? Calendar.current.date(byAdding: .day, value: 90, to: Date()) : nil }))
                            .toggleStyle(.checkbox)
                        if let expires = entry.expires {
                            DatePicker("", selection: Binding(get: { expires }, set: { entry.expires = $0 }),
                                       displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.field)
                        } else {
                            Text(t("Keybearer warnt %d Tage vorher.", Entry.expiryWarningDays))
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }

                    labeled(t("Notizen")) {
                        TextEditor(text: $entry.notes)
                            .font(.body)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 70)
                            .padding(6)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                    }
                }
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }

            Divider()
            HStack {
                if !isNew {
                    Button(t("Löschen"), role: .destructive) { pendingDelete = entry }
                }
                Spacer()
                Button(t("Abbrechen")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(t("Sichern")) {
                    if state.save(titled) { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(titled.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 540, height: 620)
        .onAppear { titleFocused = true }
        .onChange(of: entry.fields.first(where: \.isSecret)?.value ?? "") { _, value in
            // Paste a key into the field → service and variable get filled in.
            guard entry.kind == .apiKey, entry.serviceID == nil,
                  let s = ServiceCatalog.detect(secret: value) else { return }
            entry.serviceID = s.id
            entry.subtitle = s.name
            if entry.envName.isEmpty { entry.envName = s.env.first ?? "" }
        }
        .deleteConfirmation(for: $pendingDelete) { e in
            state.delete(e)
            dismiss()
        }
    }

    /// API keys are named after their service if the name is left blank; servers need one.
    private var titled: Entry { entry.kind == .apiKey ? state.titled(entry) : entry }

    private var nameField: some View {
        let automatic = entry.kind == .apiKey ? state.automaticTitle(for: entry) : ""
        return labeled(automatic.isEmpty ? t("Name") : t("Name (optional)")) {
            TextField(automatic.isEmpty ? entry.kind.titlePlaceholder : automatic, text: $entry.title)
                .focused($titleFocused)
        }
    }

    /// Switching type swaps the template as long as nothing was typed into the fields yet.
    private var kindBinding: Binding<EntryKind> {
        Binding {
            entry.kind
        } set: { newKind in
            let untouched = entry.fields.allSatisfy { f in entry.kind.template.contains { $0.label == f.label && $0.value == f.value } }
            entry.kind = newKind
            if untouched { entry.fields = newKind.template }
        }
    }

    private func addField(secret: Bool) {
        entry.fields.append(EntryField(label: secret ? t("Secret") : t("Feld"), value: "", isSecret: secret))
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func labeled<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            caption(label)
            content()
        }
    }
}

struct EditableFieldRow: View {
    @Binding var field: EntryField
    let onDelete: () -> Void
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField(t("Bezeichnung"), text: $field.label)
                    .textFieldStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                HoverIconButton(symbol: field.isSecret ? "lock.fill" : "lock.open",
                                help: field.isSecret ? t("Geheim (wird verborgen)") : t("Als geheim markieren")) {
                    field.isSecret.toggle()
                }
                HoverIconButton(symbol: "trash", help: t("Feld entfernen"), action: onDelete)
            }
            HStack(spacing: 6) {
                Group {
                    if field.isSecret && !revealed {
                        SecureField(t("Wert"), text: $field.value)
                    } else {
                        TextField(t("Wert"), text: $field.value)
                    }
                }
                .font(.system(.body, design: field.isSecret ? .monospaced : .default))
                if field.isSecret {
                    HoverIconButton(symbol: revealed ? "eye.slash" : "eye", help: t("Anzeigen")) { revealed.toggle() }
                    HoverIconButton(symbol: "wand.and.stars", help: t("Sicheres Passwort generieren")) {
                        field.value = PasswordGenerator.generate()
                        revealed = true
                    }
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
