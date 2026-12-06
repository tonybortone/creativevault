import Foundation

/// Copy for AI for prompts, skills, code and boards (`save-kinds.md` 5.2), the twin of
/// `copyForAI` in `packages/core/src/markdown.ts` for these kinds. The text of a prompt or a
/// code save always goes through `SecretText.mask`. The prompt's text, settings and
/// variables, a code save's code and a board's captions are always included; the
/// Screenshot setting decides the picture that goes with them.
extension CopyForAI {
    /// How many pictures one contact sheet holds.
    static let sheetMax = ContactSheet.maxCells

    // MARK: Markdown

    static func kindMarkdown(_ input: Input, settings: CopyForAISettings) -> [String]? {
        if isContent(input.save.kind) { return contentMarkdown(input) }
        return switch input.save.kind {
        case .prompt: promptMarkdown(input, settings: settings)
        case .code: codeMarkdown(input, settings: settings)
        case .board: boardMarkdown(input, settings: settings)
        case .note: [noteMarkdown(input)]
        case .book: bookMarkdown(input)
        default: nil
        }
    }

    /// Whether the Markdown has the save's note in it: links, posts, videos, images, prompts,
    /// code, boards and books write `Note:` themselves. Sections, pages, icons, the fonts and
    /// colours saves, animations and notes leave it out.
    public static func writesNote(_ kind: SaveKind) -> Bool {
        switch kind {
        case .link, .post, .video, .image, .prompt, .code, .board, .book: true
        default: false
        }
    }

    /// A note is its own Markdown, as written: its first line is its title. An empty note
    /// still says what it is.
    static func noteMarkdown(_ input: Input) -> String {
        let text = trimmingTrailingWhitespace(SecretText.mask(input.text ?? ""))
        return text.isEmpty ? "## \(input.save.displayTitle) (note)" : text
    }

    /// A book: its details, then its highlights as `highlights.md` holds them, without the
    /// header (`packages/core/src/markdown.ts`, `schema/fixtures/book-copy-for-ai.json`).
    static func bookMarkdown(_ input: Input) -> [String] {
        let save = input.save
        let book = save.book ?? Save.BookInfo()
        var lines = ["## \(save.displayTitle) (book)"]
        let authors = book.authorList
        if !authors.isEmpty { lines.append("\(authors.count == 1 ? "Author" : "Authors"): \(authors.joined(separator: ", "))") }
        if book.status == nil || BookStatus(rawValue: book.status ?? "") != nil {
            let status = book.readingStatus
            var line = "Status: \(status.title)"
            if status == .reading, let pages = book.pages, let page = book.currentPage, page > 0 {
                line += ", page \(page) of \(pages)"
            } else if status == .reading, let percent = book.percent {
                line += ", \(Int(percent.rounded()))%"
            } else if status != .reading, let pages = book.pages {
                line += ", \(pages) pages"
            }
            lines.append(line)
        }
        if let day = book.startedOn { lines.append("Started: \(day)") }
        if let day = book.finishedOn { lines.append("Finished: \(day)") }
        if let year = book.year { lines.append("Published: \(year)") }
        if let isbn = book.isbn { lines.append("ISBN: \(isbn)") }
        if let url = book.openLibraryURL { lines.append("Open Library: \(url.absoluteString)") }
        if let note = nonEmpty(save.note) { lines.append("Note: \(note)") }
        let text = SecretText.mask(input.text ?? "")
        let count = HighlightsMarkdown.parse(text).count
        if count == 0 {
            lines += ["", "No highlights yet."]
        } else {
            let total = input.highlightsTotal.map { $0 > count ? "first \(count) of \($0)" : "\(count)" } ?? "\(count)"
            lines += ["", "Highlights (\(total)):", "", HighlightsMarkdown.body(text)]
        }
        return lines
    }

    /// A prompt save with a named skill. A code save changed from a skill keeps the skill's
    /// fields in save.json, but it is code.
    static func isSkill(_ save: Save) -> Bool { save.kind == .prompt && save.prompt?.skill?.name?.isEmpty == false }

    /// Markdown when the prompt is Markdown or a skill.
    static func promptFormat(_ save: Save) -> TextFormat {
        isSkill(save) ? .markdown : (save.prompt?.textFormat ?? .text)
    }

    /// The picture results: as the app counted them, else the picture files save.json lists.
    /// A result this release cannot show is never described as an image.
    static func resultCount(_ input: Input) -> Int {
        input.results > 0 ? input.results : (input.save.files?.results ?? []).filter(TextFiles.isPicture).count
    }

    /// A board's website, by the rule createBoard uses: only while every picture has a web
    /// address on the one site the board names.
    static func boardSource(_ save: Save) -> String? {
        guard !save.source.url.lowercased().hasPrefix("file:"), let site = URLScrub.domain(of: save.source.url)?.lowercased() else { return nil }
        let items = save.board?.items ?? []
        let oneSite = !items.isEmpty && items.allSatisfy { item in
            item.sourceURL.flatMap(URLScrub.domain(of:))?.lowercased() == site
        }
        return oneSite ? save.source.url : nil
    }

    static func picturesAttached(_ input: Input, settings: CopyForAISettings) -> Bool {
        settings.screenshot && input.attachment != .none
    }

    static func promptMarkdown(_ input: Input, settings: CopyForAISettings) -> [String] {
        let save = input.save
        let skill = isSkill(save)
        let format = promptFormat(save)
        var lines = ["## \(save.displayTitle) (\(skill ? "skill" : "prompt"))"]
        if let tool = PromptTool.name(of: save.prompt) { lines.append("Tool: \(tool)") }
        if skill, let description = save.prompt?.skill?.description, !description.isEmpty { lines.append("Description: \(description)") }
        if settings.sourceLink, let source = sourceURL(save) { lines.append("Source: \(source)") }
        if let settingsList = save.prompt?.settings, !settingsList.isEmpty {
            lines.append("Settings:")
            lines.append(contentsOf: settingsList.map { "- \($0.key): \($0.value)" })
        }
        let text = input.text ?? ""
        let names = PromptText.variables(in: text, format: format).map(\.name)
        if !names.isEmpty { lines.append("Variables: \(names.joined(separator: ", "))") }
        if nonEmpty(text) != nil {
            lines.append(contentsOf: codeBlock(SecretText.mask(text), language: format == .markdown ? "markdown" : "text"))
        }
        let results = resultCount(input)
        if results > 0 {
            let count = results == 1 ? "1 image" : "\(results) images"
            let attached = picturesAttached(input, settings: settings)
            lines.append("Results: \(count)" + (attached ? (results == 1 ? ", attached" : ", attached as one sheet") : ""))
        }
        if let note = nonEmpty(save.note) { lines.append("Note: \(note)") }
        return lines
    }

    static func codeMarkdown(_ input: Input, settings: CopyForAISettings) -> [String] {
        let save = input.save
        let language = save.code?.language ?? CodeLanguage.plainText
        var lines = ["## \(save.displayTitle) (code)"]
        if settings.sourceLink, let source = sourceURL(save) { lines.append("Source: \(source)") }
        lines.append("Language: \(CodeLanguage.languageName(language))")
        if let fileName = nonEmpty(save.code?.fileName) { lines.append("File: \(fileName)") }
        // A code save's own code is always included, whatever the Code setting.
        if let text = nonEmpty(input.text) {
            let fence = CodeLanguage.language(language) == nil ? CodeLanguage.plainText : language
            lines.append(contentsOf: codeBlock(SecretText.mask(text), language: fence))
        }
        if let note = nonEmpty(save.note) { lines.append("Note: \(note)") }
        return lines
    }

    /// A board's pictures, one line each: the caption with its site, `Picture from <site>`,
    /// or `Picture`.
    static func boardLines(_ input: Input) -> [(caption: String?, site: String?)] {
        let items = input.save.board?.items ?? []
        let captions = input.captions.isEmpty ? items.map { $0.caption ?? "" } : input.captions
        let count = max(items.count, captions.count)
        return (0..<count).map { index in
            let caption = index < captions.count ? captions[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let source = index < items.count ? items[index].sourceURL : nil
            return (caption.isEmpty ? nil : caption, source.flatMap(URLScrub.domain(of:)))
        }
    }

    static func boardMarkdown(_ input: Input, settings: CopyForAISettings) -> [String] {
        let save = input.save
        let pictures = boardLines(input)
        let count = pictures.count
        var lines = ["## \(save.displayTitle) (board)"]
        // Only a board whose pictures all come from one website has a source.
        if settings.sourceLink, let source = boardSource(save) { lines.append("Source: \(source)") }
        if count > 0 {
            var line = "Images: \(count)"
            if picturesAttached(input, settings: settings) {
                line += count <= sheetMax
                    ? ", attached as one sheet numbered 1 to \(count)"
                    : ", the first \(sheetMax) attached as one sheet numbered 1 to \(sheetMax), \(count - sheetMax) more not attached"
            }
            lines.append(line)
        }
        for (index, picture) in pictures.enumerated() {
            let text: String
            switch (picture.caption, picture.site) {
            case let (caption?, site?): text = "\(caption) (\(site))"
            case let (caption?, nil): text = caption
            case let (nil, site?): text = "Picture from \(site)"
            case (nil, nil): text = "Picture"
            }
            lines.append("\(index + 1). \(text)")
        }
        if let note = nonEmpty(save.note) { lines.append("Note: \(note)") }
        return lines
    }

    // MARK: JSON

    static func kindJSON(_ input: Input, settings: CopyForAISettings) -> [String: Any]? {
        if isContent(input.save.kind) { return contentJSON(input) }
        let save = input.save
        var object: [String: Any] = ["title": save.displayTitle, "kind": isSkill(save) ? "skill" : save.kind.rawValue]
        if settings.sourceLink { object["source"] = sourceURL(save) }
        if let note = nonEmpty(save.note) { object["note"] = note }
        switch save.kind {
        case .prompt:
            if let tool = PromptTool.name(of: save.prompt) { object["tool"] = tool }
            let format = promptFormat(save)
            let text = input.text ?? ""
            var prompt: [String: Any] = [
                "text": SecretText.mask(text),
                "format": format.rawValue,
                "settings": (save.prompt?.settings ?? []).map { ["key": $0.key, "value": $0.value] },
                "variables": PromptText.variables(in: text, format: format).map(\.name),
            ]
            if let description = save.prompt?.skill?.description, isSkill(save) { prompt["description"] = description }
            object["prompt"] = prompt
            let results = resultCount(input)
            if results > 0 { object["results"] = ["count": results, "attached": picturesAttached(input, settings: settings)] }
        case .code:
            var code: [String: Any] = ["language": save.code?.language ?? CodeLanguage.plainText]
            if let fileName = nonEmpty(save.code?.fileName) { code["fileName"] = fileName }
            code["text"] = SecretText.mask(input.text ?? "")
            object["code"] = code
        case .note:
            object["text"] = SecretText.mask(input.text ?? "")
        case .book:
            let book = save.book ?? Save.BookInfo()
            object["authors"] = book.authorList
            object["status"] = book.readingStatus.rawValue
            if let pages = book.pages { object["pages"] = pages }
            if let page = book.currentPage { object["currentPage"] = page }
            if let percent = book.percent { object["percent"] = percent }
            if let day = book.startedOn { object["startedOn"] = day }
            if let day = book.finishedOn { object["finishedOn"] = day }
            if let year = book.year { object["year"] = year }
            if let isbn = book.isbn { object["isbn"] = isbn }
            if let url = book.openLibraryURL { object["openLibrary"] = url.absoluteString }
            object["highlights"] = HighlightsMarkdown.parse(SecretText.mask(input.text ?? "")).map { highlight -> [String: Any] in
                var entry: [String: Any] = ["text": highlight.text]
                if let note = highlight.note { entry["note"] = note }
                if let page = highlight.page { entry["page"] = page }
                if let location = highlight.location { entry["location"] = location }
                if let added = highlight.added { entry["added"] = added }
                return entry
            }
        case .board:
            let attached = picturesAttached(input, settings: settings)
            let items = save.board?.items ?? []
            object["images"] = boardLines(input).enumerated().map { index, picture -> [String: Any] in
                var image: [String: Any] = ["number": index + 1, "attached": attached && index < sheetMax]
                if let caption = picture.caption { image["caption"] = caption }
                if index < items.count, let source = items[index].sourceURL { image["source"] = source }
                return image
            }
            object["attached"] = attached
            object["source"] = settings.sourceLink ? boardSource(save) : nil
        default:
            return nil
        }
        return object
    }

    // MARK: Summary

    /// "Copied for AI: the prompt and 2 results", "the skill", "the code", "6 images on one
    /// sheet", "12 of 20 images on one sheet".
    static func kindSummary(_ input: Input, attached: Bool) -> String? {
        if isContent(input.save.kind) { return contentSummary(input, attached: attached) }
        let save = input.save
        switch save.kind {
        case .prompt:
            if isSkill(save) { return "Copied for AI: the skill" }
            let results = resultCount(input)
            guard attached, results > 0 else { return "Copied for AI: the prompt" }
            return "Copied for AI: the prompt and \(results == 1 ? "1 result" : "\(results) results")"
        case .code:
            return "Copied for AI: the code"
        case .note:
            return "Copied for AI: the note"
        case .book:
            let count = HighlightsMarkdown.parse(input.text ?? "").count
            return count == 0 ? "Copied for AI: the book" : "Copied for AI: the book and \(count == 1 ? "1 highlight" : "\(count) highlights")"
        case .board:
            let count = boardLines(input).count
            guard attached, count > 0 else { return "Copied for AI: the board" }
            if count > sheetMax { return "Copied for AI: \(sheetMax) of \(count) images on one sheet" }
            return "Copied for AI: \(count == 1 ? "1 image" : "\(count) images") on one sheet"
        default:
            return nil
        }
    }
}
