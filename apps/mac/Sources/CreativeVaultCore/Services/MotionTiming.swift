import Foundation

/// An animation's timing as the inspector lists it: Duration, Easing, Delay, Trigger and
/// Properties. A short value, or a short list on one line, sits on the row next to its label;
/// a longer list (several easings or properties) or a long value goes under the label, one
/// item per line, so a value never breaks in the middle of a word or runs out of its card. No
/// SwiftUI here, so the rule is tested on its own.
public enum MotionTiming {
    public struct Row: Equatable, Sendable {
        public var label: String
        public var values: [String]

        public init(label: String, values: [String]) {
            self.label = label
            self.values = values
        }

        /// The values on one line: "80ms, 80ms, 0ms".
        public var inlineText: String { values.joined(separator: ", ") }

        /// Short enough, all on one line, to sit next to its label.
        public var isInline: Bool { inlineText.count <= MotionTiming.inlineLimit }
    }

    /// The longest line, in characters, that still sits next to its label. At 12 pt
    /// monospaced, about what the inspector's card leaves beside the longest label.
    public static let inlineLimit = 16

    public static func rows(_ motion: Save.Motion?) -> [Row] {
        guard let motion else { return [] }
        var rows: [Row] = []
        if let duration = motion.duration { rows.append(Row(label: "Duration", values: ["\(CopyForAI.milliseconds(duration)) ms"])) }
        if let easing = motion.easing { append("Easing", items(easing), to: &rows) }
        if let delay = motion.delay { append("Delay", items(delay), to: &rows) }
        if let trigger = motion.trigger { append("Trigger", items(trigger), to: &rows) }
        if let properties = motion.properties { append("Properties", properties.flatMap(items), to: &rows) }
        return rows
    }

    private static func append(_ label: String, _ values: [String], to rows: inout [Row]) {
        if !values.isEmpty { rows.append(Row(label: label, values: values)) }
    }

    /// "cubic-bezier(0.2, 0.8, 0.2, 1), ease-out" into its two items: split at the commas
    /// outside brackets, each trimmed, empty ones left out.
    public static func items(_ text: String) -> [String] {
        var items: [String] = []
        var current = ""
        var depth = 0
        for character in text {
            switch character {
            case "(", "[": depth += 1
            case ")", "]": depth = max(0, depth - 1)
            case "," where depth == 0:
                items.append(current)
                current = ""
                continue
            default: break
            }
            current.append(character)
        }
        items.append(current)
        return items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
