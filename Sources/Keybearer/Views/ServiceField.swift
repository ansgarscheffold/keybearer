import SwiftUI

/// Text field with live suggestions from the service catalog (logos included).
struct ServiceField: View {
    @Binding var text: String
    @Binding var serviceID: String?
    var placeholder: String
    var onPick: (Service) -> Void = { _ in }

    @FocusState private var focused: Bool
    @State private var hovered: String?

    private var selected: Service? { ServiceCatalog.service(serviceID) }
    private var suggestions: [Service] {
        guard focused, selected?.name != text else { return [] }
        return ServiceCatalog.search(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let selected {
                    ServiceTile(service: selected, size: 20)
                        .transition(.scale.combined(with: .opacity))
                }
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { if let first = suggestions.first { pick(first) } }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(focused ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.15)))

            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { s in
                        HStack(spacing: 10) {
                            ServiceTile(service: s, size: 22)
                            Text(s.name)
                            Spacer()
                            Text(s.domain).font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(hovered == s.id ? Color.accentColor.opacity(0.15) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onHover { if $0 { hovered = s.id } }
                        .onTapGesture { pick(s) }
                    }
                }
                .padding(4)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            }
        }
        .animation(.snappy(duration: 0.2), value: suggestions.map(\.id))
        .animation(.snappy(duration: 0.2), value: serviceID)
        .onChange(of: text) { _, new in
            if let selected, selected.name != new { serviceID = nil }
        }
    }

    private func pick(_ s: Service) {
        serviceID = s.id
        text = s.name
        onPick(s)
        focused = false
    }
}
