import SwiftUI

struct AboutView: View {
    static let donateURL = URL(string: "https://buymeacoffee.com/ansgarscheffold")!

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(t("Version")) \(v) (\(b))"
    }

    var body: some View {
        VStack(spacing: 18) {
            AppLogo(size: 104)
            VStack(spacing: 4) {
                Text("Keybearer")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text(version)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("One vault to hold them all.")
                    .font(.system(.title3, design: .serif).italic())
                    .padding(.top, 8)
                Text(t("Deine API-Keys und Server-Zugänge – verschlüsselt auf deinem Mac und in Sekunden griffbereit."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }

            Divider().padding(.horizontal, 20)

            VStack(spacing: 6) {
                Text(t("Entwickelt von")).font(.caption).foregroundStyle(.tertiary).textCase(.uppercase)
                Text("Dr. med. Ansgar Scheffold").font(.headline)
                Text("Scheffold Digital Systems").foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    Link(destination: URL(string: "https://www.ansgarscheffold.com")!) {
                        Label("www.ansgarscheffold.com", systemImage: "globe")
                    }
                    Link(destination: URL(string: "mailto:info@ansgarscheffold.com")!) {
                        Label("info@ansgarscheffold.com", systemImage: "envelope")
                    }
                }
                .font(.callout)
                .padding(.top, 6)
            }

            VStack(spacing: 8) {
                Text(t("Keybearer ist kostenlos und Open Source. Wenn es dir Zeit spart, freue ich mich über einen Kaffee."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Link(destination: Self.donateURL) {
                    Label(t("Spendier mir einen Kaffee"), systemImage: "cup.and.saucer.fill")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color(red: 1, green: 0.87, blue: 0.0)))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            }

            Text("© 2026 Scheffold Digital Systems")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 36)
        .padding(.top, 34)
        .padding(.bottom, 24)
        .frame(width: 460)
        .background(BrandBackground())
    }
}
