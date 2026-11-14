import CreativeVaultCore
import Foundation

// `CreativeVault --build-info` prints which build this is and exits before any window, setup
// or Chrome manifest work, so `scripts/check-distribution.sh` can check the app as well as the
// host for the owner marker.
if CommandLine.arguments.contains("--build-info") {
    print("CreativeVault, \(BuildInfo.edition)")
    exit(0)
}

MainActor.assumeIsolated {
    CreativeVaultApp.main()
}
