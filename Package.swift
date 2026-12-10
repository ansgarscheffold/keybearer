// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Keybearer",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Keybearer",
            path: "Sources/Keybearer",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
