import Foundation

/// Safe, Finder friendly folder names (docs/spec.md, section 1).
public enum FolderNames {
    /// Longest slug we put in a folder name.
    public static let maxSlugLength = 48

    /// Lowercase ASCII words joined by single hyphens.
    /// "Brand, DesignCheer" becomes "brand-designcheer", "Café Über" becomes "cafe-uber".
    public static func slug(_ text: String, maxLength: Int = maxSlugLength) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var result = ""
        var lastWasSeparator = true
        for scalar in folded.lowercased().unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                lastWasSeparator = false
            } else if !lastWasSeparator {
                result.append("-")
                lastWasSeparator = true
            }
        }
        while result.hasSuffix("-") { result.removeLast() }
        if result.count > maxLength {
            result = String(result.prefix(maxLength))
            while result.hasSuffix("-") { result.removeLast() }
        }
        return result
    }

    /// Folder name for a save: date, slug, then the id, so saves sort well in Finder.
    /// `2026-11-13-linear-hero-01JD8...`
    public static func saveFolder(title: String, id: String, date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
        let slugged = slug(title)
        let safeID = slug(id, maxLength: 32).uppercased()
        return [day, slugged.isEmpty ? "save" : slugged, safeID.isEmpty ? ULID.make(date: date) : safeID].joined(separator: "-")
    }

    /// Folder name for a new space that does not clash with existing ones.
    public static func spaceFolder(for name: String, existing: Set<String>) -> String {
        let base = slug(name).isEmpty ? "space" : slug(name)
        var candidate = base
        var n = 2
        while existing.contains(candidate) {
            candidate = "\(base)-\(n)"
            n += 1
        }
        return candidate
    }

    /// True for a single, safe path component: no slashes, no `..`, no hidden names.
    public static func isSafeComponent(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 255 else { return false }
        guard !name.hasPrefix("."), !name.contains("/"), !name.contains(":"), !name.contains("\0") else { return false }
        return name != "." && name != ".."
    }
}
