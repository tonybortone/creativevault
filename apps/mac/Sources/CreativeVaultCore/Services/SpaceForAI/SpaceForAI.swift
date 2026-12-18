import Foundation

/// A whole space or folder for an AI chat, as one PDF (docs/spec.md, section 5). Chats take the
/// first file of a paste, so everything travels in one: every save with its number, picture and
/// details, then the texts and the code under the same numbers.
///
/// Claude looks at the pictures of a PDF of up to 100 pages; past that it reads the words only.
/// The file also has to leave room in the chat to talk about it. So it never grows past
/// `maxPages` and about `maxTokens`: a large space puts more saves on a page and leaves long code
/// out, and the file says what is not in it. Nothing is dropped in silence.
///
/// This type decides what goes in, with every line already broken to its column, so the number
/// of pages is known before anything is drawn. `SpacePDF` draws it.
public struct SpaceForAI: Sendable {
    /// One save, under the number it has everywhere in the file.
    public struct Entry: Sendable, Identifiable {
        public var number: Int
        public var id: String
        public var title: String
        /// What it is, as a heading says it: "section", "animation", "skill".
        public var kind: String
        /// The same, as it is counted: "colour" for "colours".
        var counted: String
        /// Its details, one per line: "Source: https://…", "Fonts: Inter 600".
        public var facts: [String]
        public var pictures: [Picture]
        /// The text of a prompt, code save, note or book.
        public var texts: [Block] = []
        /// The HTML and CSS of a section, a page or an animation, when they fit.
        public var code: [Block] = []
        /// It has HTML or CSS, too long for this file.
        public var codeLeftOut = false
        /// Its HTML or CSS is named in its save.json and could not be read.
        public var codeUnread = false
        /// Its details are longer than this file has room for: they end in "…".
        public var factsCut = false
        /// The size of its picture when it has one alone: a tall one is shown in parts.
        var natural: CGSize?

        var heading: String { "\(number). \(title)\(ending)" }
        /// What a heading cut to one line keeps.
        var ending: String { " (\(kind))" }
    }

    public struct Block: Hashable, Sendable {
        /// "html", "css", "swift". Nil for words.
        public var language: String?
        public var text: String
    }

    public struct Picture: Hashable, Sendable {
        public enum Source: Hashable, Sendable {
            /// The first of these files that can be read as a picture.
            case file([URL])
            /// Frames of a recording, in order; else the first file that can be read.
            case video(URL, otherwise: [URL])
        }
        public var source: Source
        /// The number on a board's picture or a prompt's result.
        public var label: String?
    }

    /// One place on a page: a save's pictures and its details.
    struct Cell: Sendable {
        var heading: String
        /// The end of the heading that stays when the title is cut.
        var ending: String
        var pictures: [Picture]
        var facts: [String]
    }

    /// One line of a text column.
    struct Line: Hashable, Sendable {
        enum Style: Hashable, Sendable { case heading, label, text }
        var style: Style
        var text: String
    }

    public var name: String
    /// Every save asked for, also the ones that are not in the file.
    public var total: Int
    public var entries: [Entry]
    /// Saves whose files are still on their way to this Mac.
    public var waiting: Int
    /// Saves past what one file holds, the oldest.
    public var omitted: Int

    var layout: SpacePDF.Layout
    var cells: [Cell]
    /// The words at the top of the first page.
    var overview: [String]
    /// Every save by number and title, under the overview.
    var contents: [Line]
    /// The texts and the code.
    var flow: [Line]

    // MARK: Limits

    /// More pages and Claude stops looking at the pictures.
    public static let maxPages = 100
    /// About what the whole file may cost, of the 200,000 tokens a chat commonly holds.
    static let maxTokens = 130_000
    /// What Claude pays to look at a page, besides its words.
    static let tokensPerPage = 1_568
    static let maxPicturePages = 50
    static let maxSaves = 1_000
    /// The HTML and CSS of sections, pages and animations, all together, with the pages they fill.
    static let maxCodeTokens = 60_000
    /// A longer file is never read: it would not fit.
    static let maxCodeBytes = 512 * 1024
    /// Pictures of one board or prompt in one place; the next ones go to the next place.
    static let picturesPerCell = 12
    /// Lines of details every save keeps, however many saves there are.
    static let fewestFactLines = 3
    /// Kept for the words at the top of the first page.
    static let overviewTokens = 1_500
    /// The saves whose code is missing are named up to this many numbers and spans, so the list
    /// never takes the room of the other lines.
    static let mostSpans = 24
    /// Kept for the person's own texts, when they have that many: the pictures go on fuller pages
    /// before a text is cut shorter than this allows.
    static let fewestTextTokens = 20_000
    /// A text that is cut ends in a line of its own that says so: its tokens, and its lines with
    /// the label above the text.
    static let cutTokens = 30
    static let cutLines = 4

    /// About what an AI pays to read a text: a token for three characters, on the high side since
    /// code is dense, and one for each character of a script such as Chinese or Japanese.
    static func tokens(_ text: String) -> Int {
        var thirds = 0
        for unit in text.utf16 { thirds += unit < 0x0530 || (0x1E00...0x2BFF).contains(unit) ? 1 : 3 }
        return (thirds + 2) / 3
    }

    /// What is left for the text pages: lines, so the file stays within `maxPages`, and tokens,
    /// for the words and for the pages they fill.
    struct Room {
        var lines: Int
        var tokens: Int

        static func cost(lines: Int, words: Int) -> Int {
            words + (lines * tokensPerPage + SpacePDF.linesPerPage - 1) / SpacePDF.linesPerPage
        }

        func holds(lines: Int, words: Int) -> Bool { lines <= self.lines && Self.cost(lines: lines, words: words) <= tokens }

        mutating func take(lines: Int, words: Int) {
            self.lines -= lines
            tokens -= Self.cost(lines: lines, words: words)
        }

        /// An equal part of it.
        func share(of count: Int) -> Room { Room(lines: max(0, lines) / max(1, count), tokens: max(0, tokens) / max(1, count)) }
    }

    // MARK: Making it

    /// The files `make` and `SpacePDF` read for a save, to know whether it is on this Mac.
    public static func files(for item: SavedItem, settings: CopyForAISettings) -> [URL] {
        var urls = pictures(of: item, settings: settings).flatMap { picture -> [URL] in
            switch picture.source {
            case .file(let files): files.first.map { [$0] } ?? []
            case .video(let video, _): [video]
            }
        }
        if hasOwnText(item.kind), let text = item.textURL { urls.append(text) }
        return urls + codeFiles(of: item, settings: settings).map(\.url)
    }

    /// `items` in the order they are numbered. `waiting` saves are not among them. `showFolders`
    /// says where in the space each save is, for a space that has folders.
    public static func make(
        name: String,
        items: [SavedItem],
        waiting: Int = 0,
        showFolders: Bool = false,
        settings: CopyForAISettings,
        store: LibraryStore
    ) -> SpaceForAI {
        // The newest saves that surely fit, each with at least its picture on the fullest page,
        // its name and the first lines of its details and of its text.
        let densest = SpacePDF.Layout.densest
        var entries: [Entry] = []
        var places = 0
        var least = overviewTokens + 2 * tokensPerPage
        for item in items.prefix(maxSaves) {
            let pictures = pictures(of: item, settings: settings).map { here($0, store: store) }
            var entry = entry(item, number: entries.count + 1, pictures: pictures, showFolder: showFolders, settings: settings, store: store)
            if pictures.count == 1, case .file(let files) = pictures[0].source { entry.natural = SpacePDF.natural(files) }
            let needed = (pictures.count + picturesPerCell - 1) / picturesPerCell
            let words = leastWords(entry)
            guard places + needed <= maxPicturePages * densest.perPage,
                  least + words + (places + needed) * tokensPerPage / densest.perPage <= maxTokens else { break }
            places += needed
            least += words
            entries.append(entry)
        }
        let omitted = items.count - entries.count

        // The roomiest pages, or fuller ones when the details they show would take the room of the
        // texts.
        let contents = entries.map { Line(style: .text, text: SpacePDF.oneLine($0.heading, keeping: $0.ending)) }
        let front = overviewTokens + SpacePDF.pages(contents: contents.count) * tokensPerPage + contents.reduce(0) { $0 + tokens($1.text) }
        let keptForTexts = roomForTexts(entries.flatMap(\.texts))
        let others = front + entries.reduce(0) { $0 + leastInText($1) } + keptForTexts
        var layout = SpacePDF.Layout.fitting(cells: places, pages: min(maxPicturePages, (maxTokens - least) / tokensPerPage))
        var shown = entries.map { beside($0, in: layout) }
        for denser in SpacePDF.Layout.all.drop(while: { $0 != layout }).dropFirst() {
            let pagesCost = layout.pages(for: places) * tokensPerPage
            let shownWords = shown.reduce(0) { $0 + $1.words }
            guard others + pagesCost + shownWords > maxTokens else { break }
            layout = denser
            shown = entries.map { beside($0, in: denser) }
        }
        let pages = layout.pages(for: places)
        var room = Room(
            lines: SpacePDF.linesPerPage * (maxPages - SpacePDF.pages(contents: contents.count) - pages),
            tokens: maxTokens - front - pages * tokensPerPage
        )

        // Beside the picture as many details as fit there. The rest, and the details of a save
        // without a picture, go to the text pages, the shortest first, within half of the room.
        // First what every save surely gets, so nothing later can take it.
        var factsBeside: [Int: [String]] = [:]
        var apart: [(index: Int, facts: [String], words: Int)] = []
        var inText: Set<Int> = []
        for index in entries.indices {
            let entry = entries[index]
            if !entry.texts.isEmpty { room.take(lines: 2 + entry.texts.count * cutLines, words: tokens(entry.heading) + entry.texts.count * cutTokens) }
            if entry.pictures.isEmpty {
                inText.insert(index)
                let lines = entry.facts.flatMap(SpacePDF.columnLines)
                let first = firstLines(lines)
                if entry.texts.isEmpty { room.take(lines: 2, words: tokens(entry.heading)) }
                room.take(lines: first.count, words: tokens(first.joined()))
                if lines.count > first.count {
                    entries[index].facts = first
                    entries[index].factsCut = true
                    apart.append((index, entry.facts, tokens(lines.joined())))
                }
            } else {
                room.take(lines: 0, words: shown[index].words)
                factsBeside[index] = shown[index].facts
                if shown[index].isCut {
                    entries[index].factsCut = true
                    apart.append((index, entry.facts, tokens(entry.facts.joined())))
                }
            }
        }
        var details = room.share(of: 2)
        details.tokens = min(details.tokens, max(0, room.tokens - keptForTexts))
        for (index, facts, words) in apart.sorted(by: { ($0.words, $0.index) < ($1.words, $1.index) }) {
            let lines = 2 + facts.reduce(0) { $0 + SpacePDF.columnLines($1).count }
            let all = words + tokens(entries[index].heading)
            guard details.holds(lines: lines, words: all) else { continue }
            details.take(lines: lines, words: all)
            room.take(lines: lines, words: all)
            entries[index].facts = facts
            entries[index].factsCut = false
            inText.insert(index)
            if factsBeside[index] != nil { factsBeside[index] = ["Its details are in the text pages, under \(entries[index].number)."] }
        }

        // The person's own texts, the shortest first and whole; the long ones share what is left.
        let texts = entries.indices.flatMap { index in entries[index].texts.indices.map { (index: index, text: $0) } }
            .sorted { (entries[$0.index].texts[$0.text].text.utf16.count, $0.index) < (entries[$1.index].texts[$1.text].text.utf16.count, $1.index) }
        for (place, item) in texts.enumerated() {
            // Its share, and what was kept for it above.
            var share = room.share(of: texts.count - place)
            share.lines += cutLines
            share.tokens += Room.cost(lines: cutLines, words: cutTokens)
            let block = cut(entries[item.index].texts[item.text], to: share)
            entries[item.index].texts[item.text] = block
            let lines = SpacePDF.columnLines(block.text).count + 1 - cutLines
            let words = tokens(block.text) - cutTokens
            room.lines -= lines
            room.tokens -= Room.cost(lines: cutLines + lines, words: cutTokens + words) - Room.cost(lines: cutLines, words: cutTokens)
        }

        // Then the HTML and CSS, the shortest first: the most saves whole. Sized first and read
        // again when its turn comes, so the code of a large space is never all in memory.
        var codes: [(index: Int, words: Int)] = []
        room.tokens = min(room.tokens, maxCodeTokens)
        for (index, item) in zip(entries.indices, items) where !codeFiles(of: item, settings: settings).isEmpty {
            // No room for even a line of it: never read.
            guard room.holds(lines: 4, words: 0) else {
                entries[index].codeLeftOut = true
                continue
            }
            switch autoreleasepool(invoking: { code(of: item, settings: settings, store: store) }) {
            case .tooLong: entries[index].codeLeftOut = true
            case .unreadable: entries[index].codeUnread = true
            case .read(let blocks):
                guard !blocks.isEmpty else { continue }
                let words = blocks.reduce(0) { $0 + tokens($1.text) } + tokens(entries[index].heading)
                if words < room.tokens { codes.append((index, words)) } else { entries[index].codeLeftOut = true }
            }
        }
        for (index, words) in codes.sorted(by: { ($0.words, $0.index) < ($1.words, $1.index) }) {
            entries[index].codeLeftOut = true
            guard room.holds(lines: 4, words: words), case .read(let blocks) = code(of: items[index], settings: settings, store: store) else { continue }
            let lines = 2 + blocks.reduce(0) { $0 + 1 + SpacePDF.columnLines($1.text).count }
            guard room.holds(lines: lines, words: words) else { continue }
            room.take(lines: lines, words: words)
            entries[index].code = blocks
            entries[index].codeLeftOut = false
        }

        var space = SpaceForAI(
            name: name, total: items.count + waiting, entries: entries, waiting: waiting, omitted: omitted,
            layout: layout, cells: entries.indices.flatMap { cells(of: entries[$0], facts: factsBeside[$0] ?? []) }, overview: [], contents: contents,
            flow: entries.indices.flatMap { flow(entries[$0], withFacts: inText.contains($0)) }
        )
        space.overview = space.overviewLines(items: Array(items.prefix(entries.count)), settings: settings)
        return space
    }

    /// The words a save has in the file at the least: its name in the list, what is over and
    /// beside its pictures on the fullest page, and its first lines in the text pages.
    static func leastWords(_ entry: Entry) -> Int {
        Room.cost(lines: 1, words: tokens(entry.heading)) + beside(entry, in: .densest).words + leastInText(entry)
    }

    /// What is kept for the person's own texts, with the pages they fill: all of them, or
    /// `fewestTextTokens` when they are longer. The start of a long one says how it fills a page.
    static func roomForTexts(_ texts: [Block]) -> Int {
        var words = 0
        var lines = 0
        for text in texts {
            let start = String(text.text.prefix(fewestTextTokens * 3))
            words += tokens(start)
            lines += SpacePDF.columnLines(start).count
        }
        guard words > 0 else { return 0 }
        let kept = min(words, fewestTextTokens)
        return Room.cost(lines: lines * kept / words + 1, words: kept)
    }

    /// What the text pages surely hold of a save: the first lines of its details when it has no
    /// picture, and for each text the line that says it is cut.
    static func leastInText(_ entry: Entry) -> Int {
        var words = 0
        if entry.pictures.isEmpty {
            let first = firstLines(entry.facts.flatMap(SpacePDF.columnLines))
            words += Room.cost(lines: 2 + first.count, words: tokens(entry.heading) + tokens(first.joined()))
        }
        if !entry.texts.isEmpty { words += Room.cost(lines: 2 + entry.texts.count * cutLines, words: tokens(entry.heading) + entry.texts.count * cutTokens) }
        return words
    }

    private static func firstLines(_ lines: [String]) -> [String] {
        SpacePDF.shortened(lines, to: fewestFactLines, font: SpacePDF.font(.text), width: SpacePDF.columnWidth)
    }

    /// A save on the pages of pictures: the details there is room for beside its pictures, and
    /// every word it has there, with the heading of each place and the signs over the pictures.
    static func beside(_ entry: Entry, in layout: SpacePDF.Layout) -> (facts: [String], isCut: Bool, words: Int) {
        guard !entry.pictures.isEmpty else { return ([], false, 0) }
        let lines = layout.wrapped(entry.facts)
        let first = layout.shortened(lines)
        var words = tokens(first.joined())
        for cell in cells(of: entry, facts: []) {
            words += tokens(cell.heading)
            for sign in SpacePDF.signs(over: cell, natural: entry.natural, layout: layout) { words += tokens(sign) }
        }
        let isCut = lines.count > first.count
        return (isCut ? first : entry.facts, isCut, words)
    }

    /// The places of a save's pictures, with its details in the first.
    static func cells(of entry: Entry, facts: [String]) -> [Cell] {
        stride(from: 0, to: entry.pictures.count, by: picturesPerCell).map { start in
            let end = min(start + picturesPerCell, entry.pictures.count)
            let part = entry.pictures.count <= picturesPerCell ? "" : start + 1 == end ? ", picture \(end)" : ", pictures \(start + 1) to \(end)"
            return Cell(heading: entry.heading + part, ending: entry.ending + part, pictures: Array(entry.pictures[start..<end]), facts: start == 0 ? facts : [])
        }
    }

    // MARK: One save

    static func entry(_ item: SavedItem, number: Int, pictures: [Picture], showFolder: Bool, settings: CopyForAISettings, store: LibraryStore) -> Entry {
        let save = item.save
        var facts: [String] = []
        var texts: [Block] = []
        if hasOwnText(item.kind) || item.kind == .board {
            // The lines Copy for AI writes for these, without the text, which goes whole below.
            let input = CopyForAI.Input(save: save, results: item.resultURLs.count, captions: (save.board?.items ?? []).map { $0.caption ?? "" }, attachment: CopyForAI.Input.Attachment.none)
            if item.kind != .note, let lines = CopyForAI.kindMarkdown(input, settings: settings) {
                facts = Array(lines.dropFirst().prefix { !$0.isEmpty })
            }
            if hasOwnText(item.kind) {
                if let text = store.readSaveText(item) {
                    texts = ownText(text, of: item).map { [$0] } ?? []
                } else {
                    facts.append("Its text could not be read.")
                }
            }
        } else {
            // A link is part of what content is. An animation without a recording is its code, so
            // it follows the setting, like a section.
            let isLink = item.kind == .motion ? MotionShare.preferred(for: item) == .video : CopyForAI.isContent(item.kind)
            if settings.sourceLink || isLink, let source = CopyForAI.sourceURL(save) { facts.append("Source: \(source)") }
            if let motion = CopyForAI.motionLine(save.motion) { facts.append("Motion: \(motion)") }
            if settings.fontsAndColours {
                if let fonts = CopyForAI.fontsLine(save.fonts) { facts.append("Fonts: \(fonts)") }
                if let colours = save.colours, !colours.isEmpty {
                    facts.append("Colours: \(colours.map { $0.hex.uppercased() }.joined(separator: ", "))")
                }
            }
            if let width = save.box?.width, let height = save.box?.height, width >= 1, height >= 1, width < 1e6, height < 1e6 {
                facts.append("Size on the page: \(Int(width.rounded())) × \(Int(height.rounded())) px")
            }
            if let note = CopyForAI.nonEmpty(save.note) { facts.append("Note: \(note)") }
        }
        if showFolder, let subfolder = item.subfolder {
            facts.append("Folder: \(SpaceFolder(name: subfolder, saveCount: 0).displayName)")
        }
        let kind = CopyForAI.isSkill(save) ? "skill" : item.kind == .motion ? "animation" : item.kind.rawValue
        // A note's title is its first line, and details hold the person's words too, so keys and
        // passwords are masked here as they are in the texts. A link stays whole, as in Copy for AI.
        return Entry(
            number: number, id: item.id, title: SpacePDF.clean(SecretText.mask(item.title)).replacingOccurrences(of: "\n", with: " "), kind: kind,
            counted: kind == "skill" ? kind : item.kind.displayName.lowercased(),
            facts: facts.map { SpacePDF.clean($0.hasPrefix("Source: ") ? $0 : SecretText.mask($0)) }, pictures: pictures, texts: texts
        )
    }

    static func hasOwnText(_ kind: SaveKind) -> Bool {
        [.prompt, .code, .note, .book].contains(kind)
    }

    /// The text as Copy for AI gives it, with keys and passwords masked. Nil when it is empty.
    static func ownText(_ text: String, of item: SavedItem) -> Block? {
        var text = SecretText.mask(text)
        if item.kind == .book { text = HighlightsMarkdown.parse(text).isEmpty ? "" : HighlightsMarkdown.body(text) }
        guard CopyForAI.nonEmpty(text) != nil else { return nil }
        let language: String? = switch item.kind {
        case .code: item.save.code?.language ?? CodeLanguage.plainText
        case .prompt: CopyForAI.promptFormat(item.save) == .markdown ? "markdown" : "text"
        default: nil
        }
        return Block(language: language, text: SpacePDF.clean(text))
    }

    /// A save's pictures. An image and a recording are what the save is, so those always go; the
    /// others, also an animation without a recording, follow Settings › Copy for AI › Screenshot.
    static func pictures(of item: SavedItem, settings: CopyForAISettings) -> [Picture] {
        var seen: Set<URL> = []
        // The part alone first. An SVG that cannot be read falls back to its preview. The
        // screenshot of a part is the whole visible page, which Copy for AI never sends for it.
        let files = [item.previewURL, item.fileURL(item.save.files?.preview), item.kind == .code || item.placement != nil ? nil : item.screenshotURL]
            .compactMap { $0 }.filter { seen.insert($0).inserted }
        switch item.kind {
        case .motion:
            if let video = item.videoURL { return [Picture(source: .video(video, otherwise: files))] }
        case .image: break
        case .code, .note: return []
        case .board, .prompt:
            let urls = item.kind == .board ? item.boardImageURLs : item.resultURLs
            guard settings.screenshot else { return [] }
            if !urls.isEmpty {
                return urls.enumerated().map { Picture(source: .file([$1]), label: urls.count > 1 ? "\($0 + 1)" : nil) }
            }
        default: break
        }
        guard !files.isEmpty, settings.screenshot || item.kind == .image else { return [] }
        return [Picture(source: .file(files))]
    }

    /// The picture with only the stand ins that are on this Mac: `files(for:)` asks the cloud for
    /// the first file alone, and opening one that is not here would wait for its download.
    static func here(_ picture: Picture, store: LibraryStore) -> Picture {
        func local(_ urls: some Sequence<URL>) -> [URL] { urls.filter { store.probe.state(of: $0) == .local } }
        var picture = picture
        switch picture.source {
        case .file(let files): picture.source = .file(files.prefix(1) + local(files.dropFirst()))
        case .video(let video, let otherwise): picture.source = .video(video, otherwise: local(otherwise))
        }
        return picture
    }

    /// The HTML and CSS Copy for AI would share for a section, a page or an animation. Links,
    /// posts, videos and images share their content, never their code.
    static func codeFiles(of item: SavedItem, settings: CopyForAISettings) -> [(language: String, url: URL)] {
        guard settings.code, !hasOwnText(item.kind), item.kind != .board, item.kind == .motion || !CopyForAI.isContent(item.kind) else { return [] }
        return [("html", item.htmlURL), ("css", item.cssURL)].compactMap { language, url in url.map { (language, $0) } }
    }

    enum Code {
        case read([Block]), tooLong, unreadable
    }

    /// A save's HTML and CSS without their web font rules, which can fill pages with addresses.
    static func code(of item: SavedItem, settings: CopyForAISettings, store: LibraryStore) -> Code {
        var blocks: [Block] = []
        for file in codeFiles(of: item, settings: settings) {
            guard size(of: file.url) <= maxCodeBytes else { return .tooLong }
            guard let text = store.readText(file.url, limit: maxCodeBytes) else { return .unreadable }
            guard CopyForAI.nonEmpty(text) != nil else { continue }
            blocks.append(Block(language: file.language, text: SpacePDF.clean(withoutFontRules(text))))
        }
        return .read(blocks)
    }

    static func withoutFontRules(_ code: String) -> String {
        guard code.contains("@font-face") else { return code }
        return code.replacingOccurrences(of: #"@font-face\s*\{[^{}]*\}\n*"#, with: "", options: .regularExpression)
    }

    static func size(of url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    /// The text when it fits the room, else as much as does, saying so. The label above it counts
    /// as a line.
    static func cut(_ block: Block, to room: Room) -> Block {
        let words = tokens(block.text)
        if words <= room.tokens, room.holds(lines: SpacePDF.columnLines(block.text).count + 1, words: words) { return block }
        // As many whole lines of the text as there is room for, then the start of the next one:
        // code under a licence, and a note with one long paragraph, are a short line and an
        // endless one.
        var left = room
        left.take(lines: cutLines, words: cutTokens)
        func fits(_ text: String) -> (lines: Int, words: Int)? {
            let words = tokens(text)
            guard words <= left.tokens else { return nil }
            let lines = SpacePDF.columnLines(text).count
            return left.holds(lines: lines, words: words) ? (lines, words) : nil
        }
        var end = block.text.startIndex
        for line in block.text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let size = fits(String(line)) else {
                if left.lines > 0, left.tokens > 0 {
                    let start = longestStart(of: line.prefix(left.tokens * 3)) { fits($0) != nil }
                    if !start.isEmpty { end = start.endIndex }
                }
                break
            }
            left.take(lines: size.lines, words: size.words)
            end = line.endIndex
        }
        let kept = String(block.text[..<end])
        let said = "[Cut here, \(block.text.count - kept.count) more characters. Copy this save on its own for all of it.]"
        return Block(language: block.language, text: kept.isEmpty ? said : kept + "\n" + said)
    }

    /// About the longest start of `text` that `fits`, between words when there is a space near.
    private static func longestStart(of text: Substring, fits: (String) -> Bool) -> Substring {
        if fits(String(text)) { return text }
        // Breaking a long text into lines takes time, so the last hundredth is not looked for.
        var fitting = 0
        var tooLong = text.count
        while tooLong - fitting > max(1, fitting / 100) {
            let middle = (fitting + tooLong) / 2
            if fits(String(text.prefix(middle))) { fitting = middle } else { tooLong = middle }
        }
        let start = text.prefix(fitting)
        guard let space = start.suffix(40).lastIndex(of: " "), space > start.startIndex else { return start }
        return start[..<space]
    }

    /// A save in the text pages: its heading, its details when they are nowhere else, its text
    /// and its code. Nothing when the picture pages already say it all.
    static func flow(_ entry: Entry, withFacts: Bool) -> [Line] {
        let blocks = entry.texts + entry.code
        guard withFacts || !blocks.isEmpty else { return [] }
        var lines = [Line(style: .text, text: ""), Line(style: .heading, text: SpacePDF.oneLine(entry.heading, keeping: entry.ending, style: .heading))]
        if withFacts { lines += entry.facts.flatMap(SpacePDF.columnLines).map { Line(style: .text, text: $0) } }
        for block in blocks {
            lines.append(Line(style: .label, text: block.language?.uppercased() ?? ""))
            lines += SpacePDF.columnLines(block.text).map { Line(style: .text, text: $0) }
        }
        return lines
    }

    // MARK: The first page

    func overviewLines(items: [SavedItem], settings: CopyForAISettings) -> [String] {
        var lines: [String] = []
        lines.append("\(Self.plural(entries.count, "save")) from CreativeVault, newest first: \(kindsCounted).")
        let hasFlow = !flow.isEmpty
        lines.append("Every save has a number." + (cells.isEmpty ? "" : " Its picture and details come first" + (hasFlow ? ", then the texts and the code under the same numbers." : ".")))
        if items.contains(where: { $0.kind == .motion && $0.videoURL != nil }) {
            lines.append("An animation shows frames of its recording, in order, each with its time.")
        }
        let coded = entries.filter { !$0.code.isEmpty }
        if !coded.isEmpty {
            let named = coded.contains { $0.facts.contains { $0.hasPrefix("Fonts: ") } }
            lines.append("Code has its long lines broken to fit, and no @font-face rules\(named ? ": the details name the fonts" : "").")
        }
        // What is missing, the short lines first, then the saves whose code is.
        if entries.contains(where: \.factsCut) { lines.append("Details that end in \u{2026} are cut to fit this file.") }
        if waiting > 0 { lines.append("\(Self.plural(waiting, "more save")) still downloading, not in this file.") }
        if omitted > 0 { lines.append("\(Self.plural(omitted, "older save")) not in this file: it holds no more.") }
        let out = entries.filter(\.codeLeftOut).map(\.number)
        if let spans = Self.spans(out, atMost: Self.mostSpans) {
            if !out.isEmpty { lines.append("The code of \(spans) is too long for this file. Copy \(out.count == 1 ? "that save on its own for its code" : "those saves on their own for their code").") }
        } else {
            let kinds = Self.counted(entries.filter(\.codeLeftOut))
            let rest = coded.isEmpty ? "" : " The code that fits is in the text pages, under the number of its save."
            lines.append("The code of \(out.count) saves (\(kinds)) is too long for this file.\(rest) Copy one on its own for its code.")
        }
        let unread = entries.filter(\.codeUnread).map(\.number)
        if !unread.isEmpty { lines.append("The code of \(Self.spans(unread, atMost: Self.mostSpans) ?? "\(unread.count) saves") could not be read.") }
        if settings.fontsAndColours {
            let colours = Self.ranked(items.flatMap { Set(($0.save.colours ?? []).map { $0.hex.uppercased() }) }).prefix(12)
            if !colours.isEmpty { lines.append("Colours, most used first: \(colours.map(\.name).joined(separator: ", "))") }
            let fonts = Self.ranked(items.flatMap { Set(($0.save.fonts ?? []).map(\.family)) }).prefix(8)
            if !fonts.isEmpty { lines.append("Fonts, most used first: \(fonts.map(\.name).joined(separator: ", "))") }
        }
        return lines.map { SpacePDF.clean($0) }
    }

    // MARK: Beside the file

    /// The words pasted with the PDF, one line: what it is. A chat takes the file and may take
    /// these too, so they never repeat what is in it.
    public var text: String {
        "\(name): \(Self.plural(entries.count, "save")) from CreativeVault (\(kindsCounted))"
    }

    /// "32 sections, 14 animations, 2 links".
    private var kindsCounted: String { Self.counted(entries) }

    private static func counted(_ entries: [Entry]) -> String {
        ranked(entries.map(\.counted)).map { plural($0.count, $0.name) }.joined(separator: ", ")
    }

    /// The toast: "Copied for AI: all 48 saves in one PDF. Paste it in your AI chat." `provider`
    /// is where the saves on their way come from.
    public func summary(provider: String) -> String {
        if waiting > 0 {
            return "Copied for AI: \(entries.count) of \(total) saves in one PDF. \(waiting == 1 ? "1 is" : "\(waiting) are") still downloading from \(provider)."
        }
        if omitted > 0 { return "Copied for AI: the newest \(entries.count) of \(total) saves in one PDF. Paste it in your AI chat." }
        return "Copied for AI: \(entries.count == 1 ? "1 save" : "all \(entries.count) saves") in one PDF. Paste it in your AI chat."
    }

    /// "3", "3 and 5", "1, 4 to 9 and 12": every number, in few words. Nil when they are more than
    /// `most`.
    static func spans(_ numbers: [Int], atMost most: Int = .max) -> String? {
        var runs: [ClosedRange<Int>] = []
        for number in numbers {
            if let last = runs.last, number == last.upperBound + 1 { runs[runs.count - 1] = last.lowerBound...number } else { runs.append(number...number) }
        }
        let said = runs.flatMap { run in run.count > 2 ? ["\(run.lowerBound) to \(run.upperBound)"] : run.map(String.init) }
        guard said.count <= most else { return nil }
        return said.count < 2 ? said.joined() : said.dropLast().joined(separator: ", ") + " and " + said[said.count - 1]
    }

    static func plural(_ count: Int, _ one: String) -> String { "\(count) \(count == 1 ? one : one + "s")" }

    /// The names with how often each comes, most first, then by name.
    static func ranked(_ names: [String]) -> [(name: String, count: Int)] {
        Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
            .map { (name: $0.key, count: $0.value) }
            .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }
}
