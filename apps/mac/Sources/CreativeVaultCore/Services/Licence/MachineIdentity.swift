import CryptoKit
import Foundation
import SystemConfiguration

/// How this Mac appears to Polar: a fingerprint sent as the activation's condition, and the Mac's
/// name sent as its label (the name the buyer sees on their purchase page). Made by
/// `LicenceStore.machineIdentity`, never from the hardware UUID itself.
public struct MachineIdentity: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// The hardware UUID (IOPlatformUUID).
        case hardware
        /// The record's `installID`, when the hardware UUID cannot be read.
        case installID
        /// `CREATIVEVAULT_MACHINE_FINGERPRINT`, debug builds started with `CREATIVEVAULT_SUPPORT_DIR`.
        case override
    }

    /// 64 lowercase hex characters.
    public var fingerprint: String
    /// The Mac's name, trimmed, at most 100 characters, "Mac" when empty.
    public var name: String
    public var source: Source

    public init(fingerprint: String, name: String, source: Source) {
        self.fingerprint = fingerprint
        self.name = name
        self.source = source
    }

    /// SHA 256 of "creativevault-activation:" plus the UUID in upper case. A different prefix from
    /// `OwnerBinding`, so the owner fingerprint compiled into an owner build never matches an
    /// activation. Changing this formula makes every Mac look moved, so a test pins it.
    public static func fingerprint(uuid: String) -> String {
        sha256("creativevault-activation:" + uuid.uppercased())
    }

    /// SHA 256 of "creativevault-install:" plus the install id in lower case.
    public static func fingerprint(installID: String) -> String {
        sha256("creativevault-install:" + installID.lowercased())
    }

    /// The Mac's name from System Settings › General › About. SystemConfiguration, not AppKit, so
    /// the Chrome host and Core can use it too.
    public static func computerName() -> String? {
        SCDynamicStoreCopyComputerName(nil, nil) as String?
    }

    /// The name as Polar stores it: trimmed, at most 100 characters, "Mac" when empty.
    public static func displayName(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Mac" }
        return String(trimmed.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True for 64 hex characters.
    public static func isFingerprint(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy(\.isHexDigit)
    }

    private static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
