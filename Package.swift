// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Starscream",
    platforms: [.macOS("26.0")],  // Liquid Glass (NSGlassEffectView)
    targets: [
        .target(name: "StarscreamCore"),
        .executableTarget(name: "Starscream", dependencies: ["StarscreamCore"]),
        .testTarget(name: "StarscreamCoreTests", dependencies: ["StarscreamCore"]),
    ],
    swiftLanguageModes: [.v5]
)
