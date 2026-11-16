import Foundation
import Testing

@Suite("App icon catalog")
struct AppIconCatalogTests {
    @Test("the committed Assets.car was compiled from the current AppIcon.icon")
    func carIsCurrent() throws {
        let mac = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let car = mac.appendingPathComponent("Icon/Assets.car")
        #expect(FileManager.default.fileExists(atPath: car.path), "Icon/Assets.car is missing")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [mac.appendingPathComponent("scripts/icon-source-hash.sh").path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        let hash = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(process.terminationStatus == 0, "\(hash)")

        let stamp = try String(contentsOf: mac.appendingPathComponent("Icon/Assets.car.source-sha256"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(hash == stamp, "Icon/Assets.car is older than Icon/AppIcon.icon. Run scripts/compile-icon.sh with the Xcode in Icon/xcode-major, or take Assets.car and Assets.car.source-sha256 from the AppIcon-Assets artifact of the Mac app workflow, and commit both.")
    }
}
