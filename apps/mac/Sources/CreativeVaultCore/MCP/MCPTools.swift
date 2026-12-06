import Foundation

/// One piece of a tool result: text the AI reads, or a picture it sees.
public enum MCPContent: Equatable, Sendable {
    case text(String)
    case image(MCPPicture)

    var json: [String: Any] {
        switch self {
        case .text(let text): ["type": "text", "text": text]
        case .image(let picture): ["type": "image", "data": picture.data.base64EncodedString(), "mimeType": picture.mimeType]
        }
    }
}

/// A tool call with its arguments checked (`MCPServer.parse`).
enum MCPToolCall: Equatable {
    case listSpaces
    case listSites
    case searchSaves(query: String, kind: SaveKind?, space: String?, site: String?, limit: Int)
    case getSave(id: String)
    case getSpace(space: String, offset: Int, limit: Int, code: Bool, pictures: Bool)
}

/// What each tool answers, from one read of the library (`MCPLibrary`). The texts follow the
/// Node server they replace (packages/mcp, PR 20): the same names, lines and messages, with
/// the app's own view of the library and the app's Copy for AI text for every save.
struct MCPTools {
    static let page = 8
    static let pageMax = 25
    /// Characters of each HTML, CSS or text file: in get_space, and in get_save.
    static let spaceCode = 12_000
    static let saveCode = 200_000
    /// A get_space page stops adding saves before its text passes this many characters.
    static let pageText = 60_000
    /// Characters of a book's highlights read to count them when its text was cut: all a
    /// book's `highlights.md` may hold, so the count is of the whole file.
    static let bookText = Save.Limits.highlightsText
    static let search = 30
    static let searchMax = 100
    static let savePictures = 4

    let library: MCPLibrary
    var snapshot: LibrarySnapshot { library.snapshot }

    func run(_ call: MCPToolCall) -> [MCPContent] {
        switch call {
        case .listSpaces: listSpaces()
        case .listSites: listSites()
        case let .searchSaves(query, kind, space, site, limit): searchSaves(query: query, kind: kind, space: space, site: site, limit: limit)
        case .getSave(let id): getSave(id: id)
        case let .getSpace(space, offset, limit, code, pictures): getSpace(space, offset: offset, limit: limit, code: code, pictures: pictures)
        }
    }

    // MARK: list_spaces and list_sites

    func listSpaces() -> [MCPContent] {
        guard !snapshot.spaces.isEmpty else { return [.text("The library has no spaces yet.")] }
        let lines = snapshot.spaces.map { space in
            let saves = snapshot.items(in: .space(space.folder)).count
            var line = "- \(MCPLibrary.name(of: space)) (folder \(space.folder)): \(Self.plural(saves, "save"))"
            let pending = snapshot.pending(in: .space(space.folder)).count
            if pending > 0 { line += " (\(pending) still downloading\(library.downloadSource))" }
            return line
        }
        return [.text(lines.joined(separator: "\n"))]
    }

    func listSites() -> [MCPContent] {
        var sites: [String: Int] = [:]
        for item in snapshot.items where !item.domain.isEmpty { sites[item.site, default: 0] += 1 }
        guard !sites.isEmpty else { return [.text("No saves have a website yet.")] }
        return [.text(Self.ranked(sites).map { "- \($0.key): \(Self.plural($0.value, "save"))" }.joined(separator: "\n"))]
    }

    // MARK: search_saves

    func searchSaves(query: String, kind: SaveKind?, space name: String?, site: String?, limit: Int) -> [MCPContent] {
        var space: Space?
        if let name {
            guard let found = library.findSpace(name) else { return [.text(Self.noSpace(name))] }
            space = found
        }
        let site = site.map(MainSite.of)
        let words = SearchText.words(query)
        let names = Dictionary(snapshot.spaces.map { ($0.folder, MCPLibrary.name(of: $0)) }, uniquingKeysWith: { first, _ in first })
        let matches = snapshot.items.filter { item in
            if let space, item.spaceFolder != space.folder { return false }
            if let kind, item.kind != kind { return false }
            if let site, item.domain.isEmpty || item.site != site { return false }
            let save = item.save
            var hay = [save.title, save.note ?? "", item.kind.rawValue, save.source.url, save.source.pageTitle ?? "", save.source.domain]
            hay += (save.fonts ?? []).map(\.family) + (save.colours ?? []).map(\.hex)
            hay += [names[item.spaceFolder] ?? item.spaceFolder, item.subfolder ?? ""]
            let text = SearchText.normalise(hay.filter { !$0.isEmpty }.joined(separator: " "))
            return words.allSatisfy { text.contains($0) }
        }
        guard !matches.isEmpty else { return [.text("No saves match.")] }
        let lines = matches.prefix(limit).map { item in
            "- \(item.title) (\(item.kind.rawValue)) · id \(item.id) · space \(item.spaceFolder)" + (item.save.source.url.isEmpty ? "" : " · \(item.save.source.url)")
        }
        let more = matches.count > limit ? "\n\(matches.count - limit) more; narrow the search or raise limit." : ""
        return [.text("\(Self.plural(matches.count, "save")) match. Call get_save with an id for its code and picture.\n\(lines.joined(separator: "\n"))\(more)")]
    }

    // MARK: get_save

    func getSave(id: String) -> [MCPContent] {
        guard let item = snapshot.item(id: id) else { return [.text("No save with id \(id). Call search_saves to find one.")] }
        let save = describe(item, code: true, codeMax: Self.saveCode, pictures: Self.savePictures, bytes: MCPPictures.replyBytes)
        return save.content
    }

    // MARK: get_space

    func getSpace(_ name: String, offset: Int, limit: Int, code: Bool, pictures: Bool) -> [MCPContent] {
        guard let space = library.findSpace(name) else { return [.text(Self.noSpace(name))] }
        let entries = snapshot.items(in: .space(space.folder))
        let overview = offset == 0 ? Self.overview(MCPLibrary.name(of: space), entries) : nil
        let candidates = offset < entries.count ? Array(entries[offset..<min(offset + limit, entries.count)]) : []

        // Saves are added while the page's text stays within its budget, and its pictures
        // within one reply; the first always goes.
        var text = (overview?.count ?? 0) + 200
        var bytes = 0
        var described: [Described] = []
        for item in candidates {
            let save = describe(item, code: code, codeMax: Self.spaceCode, pictures: pictures ? 1 : 0, bytes: MCPPictures.replyBytes)
            if !described.isEmpty, text + save.text.count > Self.pageText || bytes + save.bytes > MCPPictures.replyBytes { break }
            described.append(save)
            text += save.text.count
            bytes += save.bytes
        }

        let end = offset + described.count
        var head: [String] = []
        if let overview { head.append(overview) }
        if entries.isEmpty {
            head.append("The space is empty.")
        } else if described.isEmpty {
            head.append("The space has \(Self.plural(entries.count, "save")); offset \(offset) is past the end.")
        } else {
            head.append("Saves \(offset + 1) to \(end) of \(entries.count), newest first.")
            head.append(end < entries.count
                ? "Call get_space again with offset \(end) for the next ones, until you have seen them all."
                : "That is every save in the space.")
        }
        let pending = snapshot.pending(in: .space(space.folder)).count
        if pending > 0 {
            head.append(pending == 1
                ? "1 more save is still downloading. Call get_space again in a minute to include it."
                : "\(pending) more saves are still downloading. Call get_space again in a minute to include them.")
        }
        return [.text(head.joined(separator: "\n\n"))] + described.flatMap(\.content)
    }

    // MARK: One save

    struct Described {
        var text: String
        var pictures: [MCPPicture]
        var bytes: Int { pictures.reduce(0) { $0 + $1.data.count } }
        var content: [MCPContent] { [.text(text)] + pictures.map(MCPContent.image) }
    }

    /// One save as the AI gets it: the app's Copy for AI text, what it leaves out (size, motion,
    /// colour roles, font use, the note), how many pictures go with it, where its files are,
    /// then its pictures.
    func describe(_ item: SavedItem, code: Bool, codeMax: Int, pictures max: Int, bytes: Int) -> Described {
        var pictures = MCPPictures.pictures(for: item, max: max, bytes: bytes, probe: library.probe)
        // A board none of whose own pictures can go (not on this Mac yet, too thin) still shows
        // the AI its cover, drawn from the first four.
        var cover = false
        if pictures.isEmpty, max > 0, item.kind == .board,
           let picture = MCPPictures.cover(for: item, bytes: bytes, probe: library.probe) {
            pictures = [picture]
            cover = true
        }
        var cut: [String] = []
        let read = { (url: URL?) -> String? in
            guard let url, let got = library.readText(url, max: codeMax) else { return nil }
            if got.cut { cut.append(url.path) }
            return got.text
        }
        let settings = CopyForAISettings(code: code)
        var input = CopyForAI.input(for: item, settings: settings, saveText: { read($0.textURL) }, text: read)
        if item.kind == .book, let url = item.textURL, cut.contains(url.path), let text = input.text {
            firstHighlights(&input, text: text, of: url)
        }
        // Copy for AI says a prompt's results and a board's pictures go as one sheet, the way the
        // app pastes them. Here each goes on its own, so a line of its own counts them.
        let separate = item.kind == .prompt || item.kind == .board
        if pictures.isEmpty || separate {
            // The text only says a picture is attached when one is.
            input.attachment = .none
            input.hasScreenshot = false
            input.hasImage = false
        }
        let copied = CopyForAI.trimmingTrailingWhitespace(CopyForAI.markdown(input, settings: settings))
        var lines = [copied.isEmpty ? "## \(item.title) (\(item.kind.rawValue))" : copied]
        lines += Self.details(item.save)
        if !CopyForAI.writesNote(item.kind), let note = item.save.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            lines.append("Note: \(note)")
        }
        if cover {
            lines.append("Picture attached: the cover of the board, drawn from its first pictures")
        } else if separate, !pictures.isEmpty {
            let count = MCPPictures.count(for: item, probe: library.probe)
            lines.append("Pictures attached: \(pictures.count) of \(Swift.max(count, pictures.count))")
        }
        if !cut.isEmpty { lines.append("Cut to \(codeMax) characters. Full file: \(cut.joined(separator: ", "))") }
        lines.append("Id: \(item.id)")
        lines.append("Folder: \(item.folderURL.path)")
        if let subfolder = item.subfolder { lines.append("Folder in the space: \(subfolder)") }
        let files = item.save.files
        let paths = [files?.html, files?.css, files?.text, files?.video].compactMap { $0 } + (files?.fonts ?? [])
        let listed = paths.filter { MCPLibrary.file($0, of: item) != nil }
        if !listed.isEmpty { lines.append("Files: \(listed.joined(separator: ", "))") }
        return Described(text: lines.joined(separator: "\n"), pictures: pictures)
    }

    /// A book whose highlights were cut: only the highlights that are there whole, and the
    /// count of the whole file, so the heading reads "Highlights (first 97 of 300):".
    func firstHighlights(_ input: inout CopyForAI.Input, text: String, of url: URL) {
        let whole = library.readText(url, max: Self.bookText)?.text ?? text
        let lines = TextFiles.normaliseLineEnds(text)
        // Highlights are blocks between blank lines: the last one stops where the cut is.
        if let blank = lines.range(of: "\n\n", options: .backwards) {
            let kept = String(lines[..<blank.lowerBound])
            if !HighlightsMarkdown.parse(kept).isEmpty { input.text = kept }
        }
        input.highlightsTotal = HighlightsMarkdown.parse(whole).count
    }

    /// What Copy for AI leaves out but an AI taking inspiration needs.
    static func details(_ save: Save) -> [String] {
        var lines: [String] = []
        if let width = save.box?.width, let height = save.box?.height, width != 0, height != 0 {
            lines.append("Size: \(number(width.rounded())) × \(number(height.rounded())) px")
        }
        if let motion = save.motion {
            var parts: [String] = []
            if let duration = motion.duration { parts.append("\(number(duration)) ms") }
            if let easing = filled(motion.easing) { parts.append("easing \(easing)") }
            if let delay = filled(motion.delay) { parts.append("delay \(delay)") }
            if let properties = motion.properties, !properties.isEmpty { parts.append("animates \(properties.joined(separator: ", "))") }
            if let trigger = filled(motion.trigger) { parts.append("on \(trigger)") }
            if !parts.isEmpty { lines.append("Motion: \(parts.joined(separator: ", "))") }
        }
        let roles = (save.colours ?? []).filter { filled($0.role) != nil || filled($0.name) != nil }
        if !roles.isEmpty {
            let text = roles.map { "\($0.hex.uppercased()) \([filled($0.name), filled($0.role)].compactMap { $0 }.joined(separator: ", "))" }
            lines.append("Colour roles: \(text.joined(separator: "; "))")
        }
        let usage = (save.fonts ?? []).filter { filled($0.usage) != nil }
        if !usage.isEmpty {
            lines.append("Font use: \(usage.map { "\($0.family) for \($0.usage ?? "")" }.joined(separator: "; "))")
        }
        return lines
    }

    // MARK: What a space shares

    /// What the whole space has in common: kinds, palette, fonts, motion and sites, counted by save.
    static func overview(_ name: String, _ items: [SavedItem]) -> String {
        var kinds: [String: Int] = [:]
        var colours: [String: Int] = [:]
        var fonts: [String: Int] = [:]
        var easings: [String: Int] = [:]
        var sites: [String: Int] = [:]
        var durations: [Double] = []
        for item in items {
            let save = item.save
            kinds[save.kind.rawValue, default: 0] += 1
            for hex in Set((save.colours ?? []).map { $0.hex.uppercased() }) { colours[hex, default: 0] += 1 }
            for family in Set((save.fonts ?? []).map(\.family)) { fonts[family, default: 0] += 1 }
            if let easing = filled(save.motion?.easing) { easings[easing, default: 0] += 1 }
            if let duration = save.motion?.duration { durations.append(duration) }
            if !item.domain.isEmpty { sites[item.site, default: 0] += 1 }
        }
        var lines = ["# Space: \(name)", "\(plural(items.count, "save")): \(top(kinds, SaveKind.allCases.count))"]
        if !colours.isEmpty { lines.append("Palette across the space, by how many saves use it: \(top(colours, 16))") }
        if !fonts.isEmpty { lines.append("Fonts across the space: \(top(fonts, 12))") }
        if !easings.isEmpty { lines.append("Easings: \(top(easings, 8))") }
        if let low = durations.min(), let high = durations.max() { lines.append("Durations: \(number(low)) to \(number(high)) ms") }
        if !sites.isEmpty { lines.append("Sites: \(top(sites, 12))") }
        return lines.joined(separator: "\n")
    }

    // MARK: Text helpers

    static func plural(_ count: Int, _ one: String) -> String { "\(count) \(count == 1 ? one : one + "s")" }

    static func noSpace(_ name: String) -> String { "No space called \"\(name)\". Call list_spaces to see them." }

    static func filled(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    /// Most first, then by name.
    static func ranked(_ counts: [String: Int]) -> [(key: String, value: Int)] {
        counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            let order = lhs.key.compare(rhs.key, locale: Locale(identifier: "en"))
            return order == .orderedSame ? lhs.key < rhs.key : order == .orderedAscending
        }
    }

    static func top(_ counts: [String: Int], _ max: Int) -> String {
        ranked(counts).prefix(max).map { "\($0.key) (\($0.value))" }.joined(separator: ", ")
    }

    /// A number as people write it: `320`, `320.5`, at most 2 decimals, never `320.0`.
    static func number(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
