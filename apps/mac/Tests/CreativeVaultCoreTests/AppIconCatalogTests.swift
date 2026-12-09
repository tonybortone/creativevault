import Foundation
import Testing

@Suite("App icon catalog")
struct AppIconCatalogTests {
    @Test("the committed Assets.car was compiled from the current AppIcon.icon")
    func carIsCurrent() async throws {
        let mac = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let car = mac.appendingPathComponent("Icon/Assets.car")
        #expect(FileManager.default.fileExists(atPath: car.path), "Icon/Assets.car is missing")

        // Off the test pool (see OffPool).
        let run = try await ChildRun.run(URL(fileURLWithPath: "/bin/sh"), [mac.appendingPathComponent("scripts/icon-source-hash.sh").path], errorsToOutput: true)
        let hash = run.output.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(run.status == 0, "\(hash)")

        let stamp = try String(contentsOf: mac.appendingPathComponent("Icon/Assets.car.source-sha256"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(hash == stamp, "Icon/Assets.car is older than Icon/AppIcon.icon. Run scripts/compile-icon.sh with the Xcode in Icon/xcode-major, or take Assets.car and Assets.car.source-sha256 from the AppIcon-Assets artifact of the Mac app workflow, and commit both.")
    }
}
