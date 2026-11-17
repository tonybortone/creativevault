import CreativeVaultCore
import Foundation

// `CreativeVault --build-info` prints which build this is and its Polar settings ("polar off",
// "polar production" or "polar sandbox"), then exits before any window, setup or Chrome manifest
// work, so `scripts/check-distribution.sh` can check the app as well as the host.
if CommandLine.arguments.contains("--build-info") {
    print("CreativeVault, \(BuildInfo.edition), \(PolarConfig.buildLine)")
    exit(0)
}

MainActor.assumeIsolated {
    CreativeVaultApp.main()
}
