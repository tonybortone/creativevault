import Foundation

/// Strings of Settings › Licence that come from the record, in Core so the exact words are tested.
public enum LicenceDisplay {
    /// "••••" plus the last 4 characters of the key in upper case: "••••E304". Never Polar's
    /// `display_key`.
    public static func keyHint(_ key: String) -> String {
        "\u{2022}\u{2022}\u{2022}\u{2022}" + key.trimmingCharacters(in: .whitespacesAndNewlines).suffix(4).uppercased()
    }

    /// "checked today", "checked yesterday", "checked 3 days ago" (2 to 6 days), "checked on 12 Nov"
    /// ("checked on 12 Nov 2025" in another year), "not checked online yet" for nil. A date ahead of
    /// `now` (a clock that moved) counts as today.
    public static func checked(_ date: Date?, now: Date, calendar: Calendar) -> String {
        guard let date else { return "not checked online yet" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "checked today"
        case 1: return "checked yesterday"
        case 2...6: return "checked \(days) days ago"
        default:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_GB")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            formatter.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
            return "checked on " + formatter.string(from: date)
        }
    }
}
