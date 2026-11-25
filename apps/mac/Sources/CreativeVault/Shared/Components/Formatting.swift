import Foundation

enum Formatting {
    /// Age like the Figma file: 2m, 1h, Yesterday, Mon, 12 Oct.
    static func age(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "Now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if calendar.isDate(date, inSameDayAs: now) { return "\(Int(seconds / 3600))h" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        if seconds < 6 * 24 * 3600 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return date.formatted(.dateTime.day().month(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Longer form for screen readers.
    static func spokenAge(_ date: Date, now: Date = Date()) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .wide))
    }

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static func saves(_ count: Int) -> String {
        count == 1 ? "1 save" : "\(count) saves"
    }

    /// "25 Nov 2026" for a day kept as YYYY-MM-DD, or the text as it is when it is no day.
    static func day(_ day: String) -> String {
        guard let date = DayField.date(of: day) else { return day }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func plural(_ count: Int, _ word: String) -> String {
        count == 1 ? "1 \(word)" : "\(count) \(word)s"
    }

    /// "1.2 / 4.0 s"
    static func seconds(_ value: Double) -> String {
        String(format: "%.1f", max(0, value))
    }
}
