import Foundation

/// The version people see, from the app's Info.plist. The host sits in
/// `CreativeVault.app/Contents/MacOS`, so its main bundle is the app too. A bare `swift build`
/// has no Info.plist and says "development".
public enum AppVersion {
    public static var current: String { string(from: Bundle.main.infoDictionary) }

    static func string(from info: [String: Any]?) -> String {
        guard let version = info?["CFBundleShortVersionString"] as? String, !version.isEmpty else { return "development" }
        return version
    }
}
