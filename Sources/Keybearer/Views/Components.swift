import SwiftUI
import AppKit

extension Color {
    /// Steel blue, taken from the key in the app icon.
    static let brand = Color(red: 0.30, green: 0.37, blue: 0.52)
    /// Ink, the dark body of the key.
    static let brandDeep = Color(red: 0.12, green: 0.15, blue: 0.20)
    /// Warm cream, the icon tile; used for soft glows.
    static let glow = Color(red: 0.96, green: 0.88, blue: 0.70)
}

struct AppLogo: View {
    var size: CGFloat = 96
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .shadow(color: .glow.opacity(0.28), radius: size * 0.18, y: size * 0.06)
    }
}

/// Soft brand glow behind onboarding / lock screens.
struct BrandBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(colors: [.glow.opacity(0.12), .clear], center: .top, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color.brand.opacity(0.14), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

struct PrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small) }
                else if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.extraLarge)
        .keyboardShortcut(.defaultAction)
    }
}

/// Large rounded input container with leading icon.
struct FieldBox<Content: View>: View {
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            content
                .textFieldStyle(.plain)
                .font(.system(size: 15))
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.quaternary))
    }
}

struct StepIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 34, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 76, height: 76)
            .background(
                LinearGradient(colors: [.brand, .brandDeep], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .brand.opacity(0.35), radius: 14, y: 6)
    }
}

struct EntryIcon: View {
    @Environment(AppState.self) private var state
    let entry: Entry
    var size: CGFloat = 30

    var body: some View {
        ServiceTile(service: entry.service, title: entry.title, kind: entry.kind,
                    favicon: entry.serviceID.flatMap { state.favicons[$0] }, size: size)
    }
}

/// Brand logo tile → downloaded favicon → letter tile (in that order).
struct ServiceTile: View {
    let service: Service?
    var title: String = ""
    var kind: EntryKind = .apiKey
    var favicon: NSImage? = nil
    var size: CGFloat = 30

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Group {
            if let service, let logo = ServiceCatalog.logo(for: service) {
                ZStack {
                    shape.fill(service.tint.gradient)
                    Image(nsImage: logo)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(service.isLightColor ? Color.black.opacity(0.78) : .white)
                        .padding(size * 0.22)
                }
            } else if let favicon {
                ZStack {
                    shape.fill(.white)
                    Image(nsImage: favicon).resizable().interpolation(.high).scaledToFit().padding(size * 0.1)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(.black.opacity(0.08)))
            } else {
                let name = title.isEmpty ? (service?.name ?? "") : title
                ZStack {
                    shape.fill((service?.tint ?? kind.tint).gradient)
                    if let letter = name.trimmingCharacters(in: .whitespaces).first.map({ String($0).uppercased() }) {
                        Text(letter).font(.system(size: size * 0.48, weight: .bold, design: .rounded))
                    } else {
                        Image(systemName: kind.symbol).font(.system(size: size * 0.42, weight: .semibold))
                    }
                }
                .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
    }
}

struct KindBadge: View {
    let kind: EntryKind
    var body: some View {
        Label(kind.title, systemImage: kind.symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(kind.tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(kind.tint.opacity(0.14), in: Capsule())
    }
}

struct PageDots: View {
    let count: Int
    let index: Int
    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? Color.brand : Color.secondary.opacity(0.3))
                    .frame(width: i == index ? 20 : 7, height: 7)
            }
        }
        .animation(.snappy, value: index)
    }
}

struct PasswordStrength: View {
    let password: String

    private var score: Int {
        guard !password.isEmpty else { return 0 }
        var s = 0
        if password.count >= 8 { s += 1 }
        if password.count >= 12 { s += 1 }
        if password.count >= 16 { s += 1 }
        let classes = [password.contains(where: \.isLowercase), password.contains(where: \.isUppercase),
                       password.contains(where: \.isNumber), password.contains { !$0.isLetter && !$0.isNumber }]
            .filter { $0 }.count
        if classes >= 3 { s += 1 }
        return min(max(s, 1), 4)
    }
    private var label: String { ["", t("Schwach"), t("Okay"), t("Gut"), t("Stark")][score] }
    private var color: Color { [.clear, .red, .orange, .yellow, .green][score] }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(1...4, id: \.self) { i in
                    Capsule().fill(i <= score ? color : Color.secondary.opacity(0.2)).frame(height: 4)
                }
            }
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
        }
        .animation(.snappy, value: score)
    }
}

struct Shake: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(animatableData * .pi * 4), y: 0))
    }
}

struct HoverIconButton: View {
    let symbol: String
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(hover ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { hover = $0 }
        .help(help)
    }
}

extension View {
    func card() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.quaternary.opacity(0.8)))
    }
}
