import CryptoKit
import Foundation
import IOKit

/// Ties the owner build to the owner's Mac. `scripts/install-owner.sh` compiles in a
/// fingerprint of this Mac's hardware UUID (never the UUID itself); at run time the owner
/// licence applies only when the running Mac has the same fingerprint. Copied to another Mac,
/// an owner build behaves like the standard build, trial included.
public enum OwnerBinding {
    /// This Mac's hardware UUID (IOPlatformUUID), as `ioreg` shows it.
    public static func platformUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? String
    }

    /// SHA 256 of the UUID with a fixed prefix, in lowercase hex. `install-owner.sh` computes
    /// the same with `shasum -a 256`.
    public static func fingerprint(of uuid: String) -> String {
        let digest = SHA256.hash(data: Data(("creativevault-owner:" + uuid.uppercased()).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func matches(_ fingerprint: String, uuid: String?) -> Bool {
        guard let uuid, !uuid.isEmpty, !fingerprint.isEmpty else { return false }
        return Self.fingerprint(of: uuid) == fingerprint
    }
}
