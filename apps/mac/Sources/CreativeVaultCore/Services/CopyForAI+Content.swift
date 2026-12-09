import Foundation

/// Copy for AI on saves that are content, not code (docs/spec.md section 5,
/// `schema/fixtures/copy-for-ai-kinds.json`, the twin of `contentMarkdown` in
/// `packages/core/src/markdown.ts`).
///
/// An animation pastes only the animation: its video as a file, with its link as the text. No
/// HTML, CSS, recipe, fonts, colours, screenshot or heading. Links, posts and videos (a
/// Substack article, an X or Instagram post, YouTube) paste their title and link as two plain
/// lines, the note after, with their picture. An image pastes the image itself and its link.
/// The link is part of what these saves are, so it is there whatever the Source link setting.
extension CopyForAI {
    /// The kinds that paste their content instead of code.
    public static func isContent(_ kind: SaveKind) -> Bool {
        switch kind {
        case .motion, .link, .post, .video, .image: true
        default: false
        }
    }

    // MARK: Text

    static func contentMarkdown(_ input: Input) -> [String] {
        let save = input.save
        let link = sourceURL(save)
        if save.kind == .motion { return link.map { [$0] } ?? [] }
        var lines = [save.displayTitle]
        if let link { lines.append(link) }
        if let note = nonEmpty(save.note) { lines.append("Note: \(note)") }
        return lines
    }

    static func contentJSON(_ input: Input) -> [String: Any] {
        let save = input.save
        var object: [String: Any] = ["title": save.displayTitle, "kind": save.kind.rawValue]
        if let link = sourceURL(save) { object["link"] = link }
        let attached = input.attachment != .none
        switch save.kind {
        case .motion:
            if attached { object["video"] = "attached" }
        case .image:
            if let note = nonEmpty(save.note) { object["note"] = note }
            if attached { object["image"] = "attached" }
        default:
            if let note = nonEmpty(save.note) { object["note"] = note }
            if attached { object["picture"] = "attached" }
        }
        return object
    }

    /// "Copied for AI: the video and its link", "the link and its picture", "the image and its
    /// link". `attached` is whether the video or the picture made it onto the clipboard.
    static func contentSummary(_ input: Input, attached: Bool) -> String {
        let link = sourceURL(input.save) != nil
        let what: String
        switch input.save.kind {
        case .motion:
            switch (attached, link) {
            case (true, true): what = "the video and its link"
            case (true, false): what = "the video"
            case (false, true): what = "the link. This animation has no video file"
            case (false, false): return "Copied for AI"
            }
        case .image:
            switch (attached, link) {
            case (true, true): what = "the image and its link"
            case (true, false): what = "the image"
            case (false, true): what = "the link"
            case (false, false): what = "the title"
            }
        default:
            switch (attached, link) {
            case (true, true): what = "the link and its picture"
            case (true, false): what = "the title and its picture"
            case (false, true): what = "the link"
            case (false, false): what = "the title"
            }
        }
        return "Copied for AI: " + what
    }

    // MARK: What goes with the text

    /// What a content save attaches: an animation its video, an image its image (both are the
    /// content, so always), a link, post or video its picture when Settings say so. Nil for the
    /// kinds `AppModel.copyForAIInput` works out itself.
    public static func attachment(for item: SavedItem, settings: CopyForAISettings) -> Input.Attachment? {
        switch item.kind {
        case .motion: item.videoURL != nil ? .video : Input.Attachment.none
        case .image: item.previewURL != nil ? .image : Input.Attachment.none
        case .link, .post, .video: settings.screenshot && item.previewURL != nil ? .screenshot : Input.Attachment.none
        default: nil
        }
    }

    /// The files Copy for AI reads for a save, with these settings, so a library still
    /// downloading waits for them. An animation reads its video, or its code and picture when
    /// it shares its code (`share`).
    public static func files(for item: SavedItem, settings: CopyForAISettings, share: MotionShare = .video) -> [URL] {
        switch item.kind {
        case .prompt, .code, .note, .book:
            return [item.textURL].compactMap { $0 } + (settings.screenshot && item.kind == .prompt ? item.resultURLs : [])
        case .board:
            return settings.screenshot ? item.boardImageURLs : []
        case .motion where share == .code:
            return [item.htmlURL, item.cssURL, settings.screenshot ? item.previewURL : nil].compactMap { $0 }
        case .motion:
            return [item.videoURL].compactMap { $0 }
        case .image:
            return [item.previewURL].compactMap { $0 }
        case .link, .post, .video:
            return settings.screenshot ? [item.previewURL].compactMap { $0 } : []
        default:
            let code = settings.code ? [item.htmlURL, item.cssURL] : []
            let picture = settings.screenshot ? [item.previewURL] : []
            return (code + picture).compactMap { $0 }
        }
    }

    /// The one clipboard item for a save and the toast that says what went. `png` is the
    /// picture the app could read (a section's part, a post's picture, an image, a prompt's
    /// results, a frame of an animation sharing its code), `video` the animation's file. An
    /// animation sharing its video takes the video and never a picture; every other save,
    /// and an animation sharing its code, takes the picture and never a file. The text only
    /// claims what is really attached.
    public static func clipboard(_ input: Input, settings: CopyForAISettings, png: Data?, video: URL?) -> (entry: CopyForAIClipboard, summary: String) {
        var input = input
        let code = sharesMotionCode(input)
        let sharesVideo = input.save.kind == .motion && !code
        let file = sharesVideo ? video : nil
        let picture = sharesVideo ? nil : png
        if code {
            input.attachment = picture == nil ? .none : .screenshot
            input.hasScreenshot = picture != nil
        } else if isContent(input.save.kind) {
            input.attachment = file != nil ? .video : picture == nil ? .none : (input.save.kind == .image ? .image : .screenshot)
        } else if picture == nil {
            input.attachment = .none
            input.hasScreenshot = false
            input.hasImage = false
        }
        input.hasVideo = file != nil
        let text = build(input, settings: settings)
        let entry = CopyForAIClipboard(text: text.isEmpty ? nil : text, png: picture, file: file)
        return (entry, summary(input, settings: settings, attached: file != nil || picture != nil))
    }
}
