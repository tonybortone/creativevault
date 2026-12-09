import Foundation

/// What an animation shares (docs/spec.md section 5): its recording, or its code.
///
/// The video is the animation itself: the file and its link, ready to paste into a chat, a
/// message or a document (`CopyForAI+Content.swift`). The code is what made it: the saved HTML
/// and CSS with the timing, as Markdown or JSON, like a section's code. The person picks each
/// time, from two buttons in the inspector and two items on the card and in its menus, so
/// nothing is remembered between copies. Plain Copy for AI and ⇧⌘C share the video when there
/// is one. Every other kind of save is unchanged.
public enum MotionShare: String, CaseIterable, Identifiable, Sendable {
    case video, code

    public var id: String { rawValue }

    /// What an animation can share, the video first. Code needs saved HTML or CSS, or at
    /// least its timing. Empty when it has none of them: Copy for AI then copies its link.
    public static func options(hasVideo: Bool, hasCode: Bool, hasTiming: Bool) -> [MotionShare] {
        var options: [MotionShare] = []
        if hasVideo { options.append(.video) }
        if hasCode || hasTiming { options.append(.code) }
        return options
    }

    /// What this save can share. Only animations have a choice: empty for every other kind.
    public static func options(for item: SavedItem) -> [MotionShare] {
        guard item.kind == .motion else { return [] }
        return options(
            hasVideo: item.videoURL != nil,
            hasCode: item.htmlURL != nil || item.cssURL != nil,
            hasTiming: CopyForAI.motionLine(item.save.motion) != nil
        )
    }

    /// What plain Copy for AI and ⇧⌘C share: the video when there is one, else the code.
    public static func preferred(for item: SavedItem) -> MotionShare {
        options(for: item).first ?? .video
    }

    /// On buttons: "Copy video", "Copy code".
    public var buttonTitle: String {
        switch self {
        case .video: "Copy video"
        case .code: "Copy code"
        }
    }

    /// In menus, in title case: "Copy Video", "Copy Code".
    public var menuTitle: String {
        switch self {
        case .video: "Copy Video"
        case .code: "Copy Code"
        }
    }

    /// The video is the animation kind's own play mark; the code, the code mark.
    public var icon: AppIcon {
        switch self {
        case .video: .play
        case .code: .code
        }
    }

    /// What the button's tooltip says it copies.
    public var help: String {
        switch self {
        case .video: "The recording as a video file, with its link, to paste into a chat, a message or a document"
        case .code: "The HTML, CSS and timing, to paste into an AI chat or your own code"
        }
    }
}

extension CopyForAI {
    /// True when an animation shares its code rather than its video.
    static func sharesMotionCode(_ input: Input) -> Bool {
        input.save.kind == .motion && input.motionShare == .code
    }

    /// "420 ms, ease-out, delay 80ms, on hover, animates transform, opacity". Nil when the save
    /// carries no timing at all.
    static func motionLine(_ motion: Save.Motion?) -> String? {
        guard let motion else { return nil }
        var parts: [String] = []
        if let duration = motion.duration { parts.append("\(milliseconds(duration)) ms") }
        if let easing = nonEmpty(motion.easing) { parts.append(easing) }
        if let delay = nonEmpty(motion.delay) { parts.append("delay \(delay)") }
        if let trigger = nonEmpty(motion.trigger) { parts.append("on \(trigger)") }
        if let properties = motion.properties, !properties.isEmpty { parts.append("animates \(properties.joined(separator: ", "))") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// The timing as JSON keys. Nil when there is none.
    static func motionObject(_ motion: Save.Motion?) -> [String: Any]? {
        guard let motion else { return nil }
        var entry: [String: Any] = [:]
        if let duration = motion.duration { entry["durationMs"] = duration }
        if let easing = nonEmpty(motion.easing) { entry["easing"] = easing }
        if let delay = nonEmpty(motion.delay) { entry["delay"] = delay }
        if let trigger = nonEmpty(motion.trigger) { entry["trigger"] = trigger }
        if let properties = motion.properties, !properties.isEmpty { entry["properties"] = properties }
        return entry.isEmpty ? nil : entry
    }

    /// 420 for 420.0, 12.5 for 12.5. A value too big for `Int` (a broken save.json) prints as
    /// it is instead of stopping the app.
    static func milliseconds(_ value: Double) -> String {
        Int(exactly: value).map(String.init) ?? String(value)
    }

    // MARK: Code

    /// An animation's code, like a section's: the heading, the source when the setting says
    /// so, the timing, fonts and colours when the setting says so, the HTML and CSS, and the
    /// frame of the recording as the screenshot. The code and timing are what was asked for,
    /// so they come whatever the Code setting.
    ///
    /// ```
    /// ## Northwind hero reveal (animation)
    /// Source: https://northwind.example.com
    /// Motion: 420 ms, ease-out, on hover, animates transform
    /// ```html
    /// <div class="hero">…</div>
    /// ```
    /// Screenshot: attached
    /// ```
    static func motionCodeMarkdown(_ input: Input, settings: CopyForAISettings) -> [String] {
        let save = input.save
        var lines = ["## \(save.displayTitle) (animation)"]
        if settings.sourceLink, let source = sourceURL(save) { lines.append("Source: \(source)") }
        if let motion = motionLine(save.motion) { lines.append("Motion: \(motion)") }
        if settings.fontsAndColours {
            if let fonts = fontsLine(save.fonts) { lines.append("Fonts: \(fonts)") }
            if let colours = save.colours, !colours.isEmpty {
                lines.append("Colours: \(colours.map { $0.hex.uppercased() }.joined(separator: ", "))")
            }
        }
        if let html = nonEmpty(input.html) { lines.append(contentsOf: codeBlock(html, language: "html")) }
        if let css = nonEmpty(input.css) { lines.append(contentsOf: codeBlock(css, language: "css")) }
        if settings.screenshot && input.hasScreenshot { lines.append("Screenshot: attached") }
        return lines
    }

    static func motionCodeJSON(_ input: Input, settings: CopyForAISettings) -> [String: Any] {
        let save = input.save
        var object: [String: Any] = ["title": save.displayTitle, "kind": save.kind.rawValue]
        if settings.sourceLink, let source = sourceURL(save) { object["source"] = source }
        if let motion = motionObject(save.motion) { object["motion"] = motion }
        if settings.fontsAndColours {
            object.merge(fontsAndColoursJSON(save)) { _, new in new }
        }
        var code: [String: Any] = [:]
        if let html = nonEmpty(input.html) { code["html"] = html }
        if let css = nonEmpty(input.css) { code["css"] = css }
        if !code.isEmpty { object["code"] = code }
        if settings.screenshot && input.hasScreenshot { object["screenshot"] = "attached" }
        return object
    }

    /// "Copied for AI: the code, its timing and a screenshot". Only what really went.
    static func motionCodeSummary(_ input: Input, attached: Bool) -> String {
        var parts: [String] = []
        if nonEmpty(input.html) != nil || nonEmpty(input.css) != nil { parts.append("the code") }
        if motionLine(input.save.motion) != nil { parts.append("its timing") }
        if attached { parts.append("a screenshot") }
        guard let last = parts.popLast() else { return "Copied for AI: the title" }
        return "Copied for AI: " + (parts.isEmpty ? last : parts.joined(separator: ", ") + " and " + last)
    }
}
