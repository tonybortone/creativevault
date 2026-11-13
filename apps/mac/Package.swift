// swift-tools-version: 6.0
// CreativeVault Mac app. Builds with the Command Line Tools today; an Xcode
// project can wrap these targets later for signing and notarisation.
import PackageDescription

let package = Package(
    name: "CreativeVault",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CreativeVault", targets: ["CreativeVault"]),
        .executable(name: "creativevault-host", targets: ["CreativeVaultHost"]),
        .library(name: "CreativeVaultCore", targets: ["CreativeVaultCore"]),
    ],
    targets: [
        // Models and services: the library folder, search, Copy for AI,
        // exports, licence counting and the native messaging protocol.
        // No SwiftUI here, so it is shared by the app, the host and the tests.
        .target(
            name: "CreativeVaultCore",
            path: "Sources/CreativeVaultCore"
        ),
        // The SwiftUI app, one folder per feature.
        .executableTarget(
            name: "CreativeVault",
            dependencies: ["CreativeVaultCore"],
            path: "Sources/CreativeVault",
            resources: [.process("Resources")]
        ),
        // Chrome native messaging host: com.designcheer.creativevault.
        .executableTarget(
            name: "CreativeVaultHost",
            dependencies: ["CreativeVaultCore"],
            path: "Sources/CreativeVaultHost"
        ),
        .testTarget(
            name: "CreativeVaultCoreTests",
            dependencies: ["CreativeVaultCore"],
            path: "Tests/CreativeVaultCoreTests",
            exclude: ["Fixtures"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
