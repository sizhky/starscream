// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CodexHalo",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CodexHalo", targets: ["CodexHalo"]),
        .executable(name: "CodexHaloTrigger", targets: ["CodexHaloTrigger"]),
    ],
    targets: [
        .target(name: "CodexHaloCore"),
        .executableTarget(
            name: "CodexHalo",
            dependencies: ["CodexHaloCore"]
        ),
        .executableTarget(
            name: "CodexHaloTrigger",
            dependencies: ["CodexHaloCore"]
        ),
        .testTarget(
            name: "CodexHaloCoreTests",
            dependencies: ["CodexHaloCore"]
        ),
    ]
)
