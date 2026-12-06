// swift-tools-version: 6.0
// CreativeVault Mac app. Builds with the Command Line Tools today; an Xcode
// project can wrap these targets later for signing and notarisation.
import Foundation
import PackageDescription

/// Swift Testing's macro plugin lives in `plugins/testing` inside the Command Line Tools,
/// a folder this SwiftPM does not search on its own. Add it only when the Command Line
/// Tools are the active developer folder, so an Xcode build uses Xcode's own plugin.
let commandLineTools = "/Library/Developer/CommandLineTools"
let selectedDeveloperDir = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link"))
    .flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
let activeDeveloperDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] ?? selectedDeveloperDir ?? commandLineTools
let testingPluginPath = "\(commandLineTools)/usr/lib/swift/host/plugins/testing"
let testingSettings: [SwiftSetting] =
    activeDeveloperDir.hasPrefix(commandLineTools) && FileManager.default.fileExists(atPath: testingPluginPath)
        ? [.unsafeFlags(["-plugin-path", testingPluginPath])]
        : []

let package = Package(
    name: "CreativeVault",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CreativeVault", targets: ["CreativeVault"]),
        .executable(name: "creativevault-host", targets: ["CreativeVaultHost"]),
        .executable(name: "creativevault-mcp", targets: ["CreativeVaultMCP"]),
        .library(name: "CreativeVaultCore", targets: ["CreativeVaultCore"]),
    ],
    targets: [
        // Models and services: the library folder, search, Copy for AI,
        // exports and the native messaging protocol.
        // No SwiftUI here, so it is shared by the app, the host and the tests.
        .target(
            name: "CreativeVaultCore",
            path: "Sources/CreativeVaultCore"
        ),
        // WebKit renders of saved website code: the locked web view setup the Live tab uses,
        // and the offscreen walk behind Copy for Figma. Apart from Core, so the native
        // messaging host never links WebKit.
        .target(
            name: "CreativeVaultRender",
            dependencies: ["CreativeVaultCore"],
            path: "Sources/CreativeVaultRender"
        ),
        // The SwiftUI app, one folder per feature.
        .executableTarget(
            name: "CreativeVault",
            dependencies: ["CreativeVaultCore", "CreativeVaultRender"],
            path: "Sources/CreativeVault"
        ),
        // Chrome native messaging host: com.designcheer.creativevault.
        .executableTarget(
            name: "CreativeVaultHost",
            dependencies: ["CreativeVaultCore"],
            path: "Sources/CreativeVaultHost"
        ),
        // MCP server for AI apps (Claude, Cursor and others): creativevault-mcp, inside the
        // app next to the host. Reads the library only, through Core.
        .executableTarget(
            name: "CreativeVaultMCP",
            dependencies: ["CreativeVaultCore"],
            path: "Sources/CreativeVaultMCP"
        ),
        .testTarget(
            name: "CreativeVaultCoreTests",
            dependencies: ["CreativeVaultCore"],
            path: "Tests/CreativeVaultCoreTests",
            exclude: ["Fixtures"],
            swiftSettings: testingSettings
        ),
        // Real WebKit renders, without a window. Serialized, each with a time limit.
        .testTarget(
            name: "CreativeVaultRenderTests",
            dependencies: ["CreativeVaultRender", "CreativeVaultCore"],
            path: "Tests/CreativeVaultRenderTests",
            exclude: ["Fixtures"],
            swiftSettings: testingSettings
        ),
    ],
    swiftLanguageModes: [.v5]
)
