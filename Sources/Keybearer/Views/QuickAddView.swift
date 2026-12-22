import SwiftUI
import AppKit

/// Paste-first entry creation: paste a key / token / `ssh user@host` → Keybearer fills in the rest.
struct QuickAddView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @State private var text: String
    @State private var reveal = false
    @State private var serviceName = ""
    @State private var serviceID: String?
    @State private var title = ""
    @State private var titleEdited = false
    @State private var envName = ""
    @State private var password = ""
    /// Values filled in by the detection (not by hand): replaced when another key is pasted.
    @State private var autoServiceID: String?
    @State private var autoEnvName = ""
    @FocusState private var focus: Field?

    private enum Field { case input, title, password }

    init(request: QuickAddRequest) {
        _text = State(initialValue: request.text)
    }

    // MARK: Parsing

    private struct Parsed {
        var value = ""
        var envName: String?
        var server: ServerAddress?
        var detected: Service?
        var environment: String?
    }

    private var parsed: Parsed {
        var p = Parsed()
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("export ") { raw = String(raw.dropFirst(7)) }
        // NAME=value (single .env line)
        if let (name, value) = EnvImporter.assignment(raw) {
            p.envName = name
            raw = value
        }
        p.value = raw
        p.server = p.envName == nil ? ServerAddress(raw) : nil
        if p.server == nil {
            p.detected = ServiceCatalog.identify(secret: raw, envName: p.envName).service
            p.environment = ServiceCatalog.environment(of: raw)
        }
        return p
    }

    private var isServer: Bool { parsed.server != nil }
    private var service: Service? { ServiceCatalog.service(serviceID) }

    private var masked: String {
        let v = parsed.value
        guard v.count > 10 else { return String(repeating: "•", count: v.count) }
        let head = parsed.detected?.prefixes.first { v.hasPrefix($0) }.map { $0 } ?? String(v.prefix(4))
        return head + "•••••" + String(v.suffix(4))
    }

    // MARK: View

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("Neuer Eintrag")).font(.title2.weight(.bold))
                    Text(t("Füge einen Key, Token oder ssh user@host ein – den Rest erkennt Keybearer."))
                        .foregroundStyle(.secondary)
                }

                FieldBox(symbol: "doc.on.clipboard") {
                    Group {
                        if reveal { TextField(t("Hier einfügen (⌘V)"), text: $text) }
                        else { SecureField(t("Hier einfügen (⌘V)"), text: $text) }
                    }
                    .font(.system(size: 14, design: .monospaced))
                    .focused($focus, equals: .input)
                    .onSubmit(save)
                    HoverIconButton(symbol: reveal ? "eye.slash" : "eye", help: t("Anzeigen")) { reveal.toggle() }
                    if text.isEmpty {
                        Button(t("Einfügen")) {
                            text = NSPasteboard.general.string(forType: .string)?
                                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        }
                        .controlSize(.small)
                    }
                }

                if !parsed.value.isEmpty {
                    detectionCard
                        .transition(.move(edge: .top).combined(with: .opacity))
                    if !isServer, let existing = state.entry(withSecret: parsed.value) {
                        Label(t("Dieser Key ist schon im Tresor: %@", existing.title), systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                    form
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
            .padding(24)

            Divider()
            HStack {
                Button(t("Mehr Details …")) { openFullEditor() }
                    .disabled(parsed.value.isEmpty)
                Spacer()
                Button(t("Abbrechen")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(t("Sichern")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
            .padding(16)
        }
        .frame(width: 520, height: 560)
        .animation(.smooth(duration: 0.3), value: parsed.value.isEmpty)
        .animation(.smooth(duration: 0.3), value: serviceID)
        .onAppear {
            applyDetection()
            focus = text.isEmpty ? .input : (isServer ? .password : .title)
        }
        .onChange(of: text) { applyDetection() }
    }

    private var detectionCard: some View {
        HStack(spacing: 14) {
            ServiceTile(service: isServer ? nil : service, title: displayName, kind: isServer ? .server : .apiKey,
                        favicon: serviceID.flatMap { state.favicons[$0] }, size: 48)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(displayName).font(.headline)
                    if parsed.detected != nil || isServer {
                        Label(t("Erkannt"), systemImage: "sparkles")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.brand)
                    }
                }
                HStack(spacing: 6) {
                    KindBadge(kind: isServer ? .server : .apiKey)
                    if let env = parsed.environment {
                        Text(env)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background((env == t("Live") ? Color.red : Color.orange).opacity(0.15), in: Capsule())
                            .foregroundStyle(env == t("Live") ? .red : .orange)
                    }
                    Text(isServer ? serverSummary : masked)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let docs = service?.docsURL {
                Link(destination: docs) { Image(systemName: "book") }
                    .help(t("Doku öffnen"))
            }
        }
        .padding(14)
        .card()
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isServer {
                labeled(t("Dienst")) {
                    ServiceField(text: $serviceName, serviceID: $serviceID,
                                 placeholder: t("z. B. OpenAI, Stripe, Mapbox")) { picked in
                        if envName.isEmpty { envName = picked.env.first ?? "" }
                        if !titleEdited { title = suggestedTitle(for: picked.name) }
                    }
                }
            }
            labeled(t("Name")) {
                TextField(t("Name"), text: Binding(get: { title }, set: { title = $0; titleEdited = true }))
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .title)
                    .onSubmit(save)
            }
            if isServer {
                labeled(t("Passwort")) {
                    HStack(spacing: 6) {
                        SecureField(t("Passwort (optional)"), text: $password)
                            .textFieldStyle(.roundedBorder)
                            .focused($focus, equals: .password)
                            .onSubmit(save)
                        HoverIconButton(symbol: "wand.and.stars", help: t("Sicheres Passwort generieren")) {
                            password = PasswordGenerator.generate()
                        }
                    }
                }
            } else {
                labeled(t("Variablenname (optional)")) {
                    TextField(service?.env.first ?? "MY_API_KEY", text: $envName)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                }
            }
        }
    }

    private func labeled<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: Logic

    private var displayName: String {
        if let server = parsed.server { return server.host }
        return service?.name ?? (serviceName.isEmpty ? t("Unbekannter Dienst") : serviceName)
    }

    private var serverSummary: String {
        guard let s = parsed.server else { return "" }
        return "\(s.user ?? "root")@\(s.host):\(s.port ?? "22")"
    }

    private var canSave: Bool {
        !parsed.value.isEmpty && !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func applyDetection() {
        let p = parsed
        if let server = p.server {
            serviceID = nil
            if !titleEdited { title = suggestedTitle(for: server.host) }
            return
        }
        if let detected = p.detected {
            if serviceID != detected.id {
                serviceID = detected.id
                serviceName = detected.name
            }
            autoServiceID = detected.id
        } else if serviceID != nil, serviceID == autoServiceID {
            serviceID = nil // belonged to the previously pasted key
            serviceName = ""
            autoServiceID = nil
        }
        if envName.isEmpty || envName == autoEnvName {
            envName = p.envName ?? service?.env.first ?? ""
            autoEnvName = envName
        }
        if !titleEdited {
            let base = service?.name ?? (serviceName.isEmpty ? "" : serviceName)
            title = base.isEmpty ? "" : suggestedTitle(for: base)
        }
    }

    /// "Stripe" → "Stripe (Test)" for test keys, "Stripe 2" if the name is taken.
    private func suggestedTitle(for base: String) -> String {
        var name = base
        if let env = parsed.environment, env != t("Live") { name += " (\(env))" }
        return state.freeTitle(name)
    }

    private func makeEntry() -> Entry {
        let p = parsed
        if let server = p.server {
            var e = Entry.new(.server)
            e.title = title
            e.fields[0].value = server.host
            e.fields[1].value = server.port ?? "22"
            e.fields[2].value = server.user ?? "root"
            e.fields[3].value = password
            return e
        }
        var e = Entry.new(.apiKey)
        e.title = title
        e.fields[0].value = p.value
        e.serviceID = serviceID
        e.subtitle = service?.name ?? serviceName
        e.envName = envName.trimmingCharacters(in: .whitespaces)
        return e
    }

    private func save() {
        guard canSave else { return }
        if state.save(makeEntry()) { dismiss() }
    }

    private func openFullEditor() {
        let draft = makeEntry()
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { state.editing = draft }
    }
}
