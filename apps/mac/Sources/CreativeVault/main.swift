import CreativeVaultCore
import Foundation

// `CreativeVault --build-info` prints the app's version ("CreativeVault 0.1.0"), then exits
// before any window, setup or Chrome manifest work, so `scripts/check-distribution.sh` can run
// the app as well as the host.
if CommandLine.arguments.contains("--build-info") {
    print("CreativeVault \(AppVersion.current)")
    exit(0)
}

MainActor.assumeIsolated {
    CreativeVaultApp.main()
}
