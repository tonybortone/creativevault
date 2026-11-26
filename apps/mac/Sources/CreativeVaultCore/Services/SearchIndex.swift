import Foundation

/// In memory search over title, domain, kind, space, note, the text of prompts, code and
/// board captions, and the text found in code (docs/spec.md, section 4), plus how a save looks: its colours (a hex code or a colour word),
/// its fonts and the text in its pictures, from the derived index (`DerivedRecord`). Built
/// from a snapshot; rebuilt when the folder changes, and refreshed as the derived index fills.
public struct SearchIndex: Sendable {
    public enum Field: String, Sendable { case title, author, domain, kind, space, note, body, code, colour, font, text, look }

    struct Entry: Sendable {
        var item: SavedItem
        var title: String
        /// A book's authors.
        var author: String
        var domain: String
        var kind: String
        var space: String
        var note: String
        /// The page title and the URL path the save came from.
        var page: String
        /// A prompt's text and settings, a code save's text, a board's captions.
        var body: String
        var code: String
        var visual: Visual
    }

    /// One colour of a save, with how much it counts (0 to 1).
    struct IndexedColour: Sendable {
        var lab: OKLab
        var hex: String
        var prominence: Double
        var coverage: Double?
        var role: String?
        var source: DerivedColour.Source
    }

    /// How a save looks, for search.
    struct Visual: Sendable {
        var colours: [IndexedColour] = []
        var fonts: [DerivedFont] = []
        /// Recognised text as lowercase words, each after a space, so `" word"` finds a word start.
        var text = ""
        var featurePrint: FeaturePrint?
        var hasRecord = false

        init(item: SavedItem, record: DerivedRecord?) {
            hasRecord = record != nil
            var seen = Set<String>()
            func add(_ colour: DerivedColour) {
                guard let lab = OKLab(hex: colour.hex) else { return }
                let key = "\(colour.source.rawValue)\(colour.hex)"
                guard seen.insert(key).inserted else { return }
                colours.append(IndexedColour(
                    lab: lab, hex: colour.hex, prominence: Visual.prominence(colour),
                    coverage: colour.coverage, role: colour.role, source: colour.source
                ))
            }
            if let record {
                record.colours.forEach(add)
            } else {
                // Before the Mac has looked at the save: what save.json declares.
                for colour in item.save.colours ?? [] {
                    guard let hex = OKLab.canonicalHex(colour.hex) else { continue }
                    add(DerivedColour(hex: hex, source: .save, coverage: colour.coverage, role: colour.role))
                }
            }
            if let record, !record.fonts.isEmpty {
                fonts = record.fonts
            } else {
                fonts = (item.save.fonts ?? []).compactMap { font in
                    FontName.clean(font.family).map { DerivedFont(family: $0, weights: font.weights ?? []) }
                }
            }
            if let record, !record.text.isEmpty {
                text = " " + SearchText.normalise(record.text)
                    .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                    .joined(separator: " ")
            }
            featurePrint = record?.featurePrint
        }

        static func prominence(_ colour: DerivedColour) -> Double {
            if let coverage = colour.coverage { return min(1, coverage / 0.3) }
            switch colour.source {
            case .css:
                return min(0.7, 0.25 + 0.1 * Double(colour.uses ?? 1))
            case .image:
                return 0.5
            case .save:
                switch colour.role?.lowercased() ?? "" {
                case "background", "surface", "bg": return 1
                case "accent", "primary", "brand", "button": return 0.85
                case "text", "foreground", "heading": return 0.6
                case "border", "line": return 0.4
                default: return 0.7
                }
            }
        }

        /// Share of the save in a lightness range: from the picture's colours, else from the
        /// declared background. Nil when the save has no colours.
        func share(lightness range: ClosedRange<Double>) -> Double? {
            let measured = colours.filter { $0.source == .image && $0.coverage != nil }
            if !measured.isEmpty {
                let total = measured.reduce(0) { $0 + ($1.coverage ?? 0) }
                guard total > 0 else { return nil }
                return measured.filter { range.contains($0.lab.l) }.reduce(0) { $0 + ($1.coverage ?? 0) } / total
            }
            if let background = colours.first(where: { ["background", "surface", "bg"].contains($0.role?.lowercased() ?? "") }) {
                return range.contains(background.lab.l) ? 0.9 : 0
            }
            guard let first = colours.first else { return nil }
            return range.contains(first.lab.l) ? 0.6 : 0
        }
    }

    private var entries: [Entry]
    private var positions: [String: Int]
    private var websites: [Website]

    /// - Parameters:
    ///   - codeText: loads the code of a save (HTML and CSS). Return nil to skip.
    ///   - bodyText: loads the text of a prompt or a code save, or a board's captions
    ///     (`BodyTextCache`). Return nil to skip.
    ///   - derived: what the Mac worked out about a save, when it has looked at it already.
    public init(
        snapshot: LibrarySnapshot,
        codeText: (SavedItem) -> String? = { _ in nil },
        bodyText: (SavedItem) -> String? = { _ in nil },
        derived: (SavedItem) -> DerivedRecord? = { _ in nil }
    ) {
        entries = snapshot.items.map { item in
            let spaceName = snapshot.space(item.spaceFolder)?.name ?? item.spaceFolder
            let page = [item.save.source.pageTitle, URL(string: item.save.source.url)?.path].compactMap { $0 }.joined(separator: " ")
            return Entry(
                item: item,
                title: SearchText.normalise(item.title),
                author: SearchText.normalise(item.save.book?.authorList.joined(separator: " ") ?? ""),
                // The full host, then the main site when it reads differently (`twitter.com x.com`).
                domain: SearchText.normalise(item.site == item.domain ? item.domain : "\(item.domain) \(item.site)"),
                kind: SearchText.normalise(Self.kindWords(item)),
                space: SearchText.normalise("\(spaceName) \(item.subfolder ?? "")"),
                note: SearchText.normalise(item.save.note ?? ""),
                page: SearchText.normalise(page),
                body: SearchText.normalise(bodyText(item) ?? ""),
                code: SearchText.normalise(codeText(item) ?? ""),
                visual: Visual(item: item, record: derived(item))
            )
        }
        positions = Dictionary(entries.enumerated().map { ($1.item.id, $0) }, uniquingKeysWith: { first, _ in first })
        websites = snapshot.websites
    }

    public var count: Int { entries.count }

    /// What the kind field holds: the kind, and for a prompt its tool and "skill", for code
    /// its language id and name, so `midjourney`, `swift` and `skill` find their saves.
    static func kindWords(_ item: SavedItem) -> String {
        var words = [item.kind.rawValue, item.kind.displayName]
        switch item.kind {
        case .prompt:
            if let tool = item.save.prompt?.tool { words.append(tool) }
            if let name = PromptTool.name(of: item.save.prompt) { words.append(name) }
            if item.isSkill { words.append("skill") }
        case .code:
            if let language = item.save.code?.language {
                words.append(language)
                words.append(CodeLanguage.languageName(language))
            }
        case .book:
            if let status = item.save.book?.readingStatus { words.append(status.title) }
        default:
            break
        }
        return words.joined(separator: " ")
    }

    /// Saves the Mac has looked at already (colours from the picture, text, feature print).
    public var lookedAtCount: Int { entries.filter(\.visual.hasRecord).count }

    /// The same index with newer derived records for some saves.
    public func updating(_ records: [DerivedRecord]) -> SearchIndex {
        var copy = self
        for record in records {
            guard let index = positions[record.id] else { continue }
            copy.entries[index].visual = Visual(item: entries[index].item, record: record)
        }
        return copy
    }

    // MARK: Query

    /// Saves matching every word of the query, best first. A word matches by title, site, kind,
    /// space, note, code, colour (`#5E6AD2`, `indigo`, `dark`), font (`Inter`, `600`) or the
    /// text in the pictures; the hit says which, and why, for the reason chip.
    public func search(_ query: String, kind: KindFilter = .all, space: String? = nil, site: String? = nil, limit: Int = 50) -> [SearchHit] {
        let words = SearchText.words(query)
        guard !words.isEmpty else { return [] }
        let parsed = words.map(QueryWord.init)
        let site = site.map(MainSite.of)
        let weights = parsed.compactMap(\.weight)
        var ranked: [(hit: SearchHit, rank: Double)] = []
        for entry in entries {
            guard kind.matches(entry.item.kind) else { continue }
            if let space, entry.item.spaceFolder != space { continue }
            if let site, entry.item.site != site { continue }
            var total = 0.0
            var best = Score(field: .code, value: 0, reason: nil)
            // The strongest reason any word gives, so "started free" on a save titled
            // "Get started" still says the rest was read in its picture.
            var reason: (value: Double, reason: SearchReason)?
            var matchedAll = true
            for word in parsed {
                let score = Self.score(word, in: entry, weights: weights)
                if score.value <= 0 { matchedAll = false; break }
                total += score.value
                if score.value > best.value { best = score }
                if let why = score.reason, score.value > (reason?.value ?? -1) { reason = (score.value, why) }
            }
            guard matchedAll else { continue }
            ranked.append((SearchHit(item: entry.item, score: Int(total.rounded()), field: best.field, reason: reason?.reason), total))
        }
        ranked.sort { lhs, rhs in
            lhs.rank != rhs.rank ? lhs.rank > rhs.rank : lhs.hit.item.createdAt > rhs.hit.item.createdAt
        }
        return Array(ranked.prefix(limit).map(\.hit))
    }

    /// Up to `limit` saves that look most like this one, from any site, closest first, by
    /// Vision feature print distance. Empty until the Mac has looked at the save.
    public func lookalikes(of id: String, limit: Int = 8) -> [SearchHit] {
        guard let position = positions[id], let print = entries[position].visual.featurePrint else { return [] }
        var found: [(SearchHit, Float)] = []
        for entry in entries where entry.item.id != id {
            guard let other = entry.visual.featurePrint, let distance = print.distance(to: other), distance < print.unrelatedDistance else { continue }
            let percent = print.percent(distance: distance)
            found.append((SearchHit(item: entry.item, score: percent, field: .look, reason: .looksAlike(percent: percent)), distance))
        }
        found.sort { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.item.createdAt > $1.0.item.createdAt }
        return Array(found.prefix(limit).map(\.0))
    }

    /// The colours of a save to show as swatches: declared first, then the picture's, then
    /// the code's, without near repeats.
    public func colours(of id: String, limit: Int = 8) -> [String] {
        guard let position = positions[id] else { return [] }
        var shown: [OKLab] = []
        var result: [String] = []
        let ordered = entries[position].visual.colours.sorted { lhs, rhs in
            let order: [DerivedColour.Source: Int] = [.save: 0, .image: 1, .css: 2]
            if lhs.source != rhs.source { return order[lhs.source]! < order[rhs.source]! }
            return lhs.prominence > rhs.prominence
        }
        for colour in ordered where result.count < limit {
            guard shown.allSatisfy({ $0.distance(to: colour.lab) > 0.03 }) else { continue }
            shown.append(colour.lab)
            result.append(colour.hex)
        }
        return result
    }

    /// The fonts of a save, the declared ones first.
    public func fonts(of id: String) -> [DerivedFont] {
        positions[id].map { entries[$0].visual.fonts } ?? []
    }

    /// True once the Mac has looked at this save.
    public func hasLooked(at id: String) -> Bool {
        positions[id].map { entries[$0].visual.hasRecord } ?? false
    }

    /// Websites whose main site or one of whose hosts contains the query, so a writer's
    /// name finds the Substack website.
    public func websites(matching query: String) -> [Website] {
        let words = SearchText.words(query)
        guard !words.isEmpty else { return [] }
        return websites.filter { $0.matches(words) }
    }

    // MARK: Scoring

    /// A query word, read once: as text, and maybe as a colour or a font weight.
    struct QueryWord {
        var text: String
        var hex: OKLab?
        var colourWord: ColourWord?
        var weight: Int?

        init(_ word: String) {
            text = word
            hex = word.hasPrefix("#") ? OKLab(hex: word) : nil
            colourWord = ColourWord.named(word)
            weight = FontName.weight(word)
        }
    }

    struct Score {
        var field: Field
        var value: Double
        var reason: SearchReason?
    }

    private static func score(_ word: QueryWord, in entry: Entry, weights: [Int]) -> Score {
        var best = textScore(word.text, in: entry)
        for candidate in [colourScore(word, in: entry.visual), fontScore(word, in: entry.visual, weights: weights)] {
            if let candidate, candidate.value > best.value { best = candidate }
        }
        return best
    }

    private static func textScore(_ word: String, in entry: Entry) -> Score {
        if SearchText.hasWordPrefix(entry.title, word) { return Score(field: .title, value: 100) }
        if entry.title.contains(word) { return Score(field: .title, value: 60) }
        if !entry.author.isEmpty {
            if SearchText.hasWordPrefix(entry.author, word) { return Score(field: .author, value: 58, reason: .author) }
            if word.count >= 3, entry.author.contains(word) { return Score(field: .author, value: 40, reason: .author) }
        }
        if entry.domain.hasPrefix(word) { return Score(field: .domain, value: 55) }
        if entry.domain.contains(word) { return Score(field: .domain, value: 45) }
        if entry.kind.contains(word) { return Score(field: .kind, value: 30) }
        if entry.space.contains(word) { return Score(field: .space, value: 30) }
        if !entry.visual.text.isEmpty {
            if entry.visual.text.contains(" " + word) { return Score(field: .text, value: 25, reason: .textInImage) }
            if word.count >= 4, entry.visual.text.contains(word) { return Score(field: .text, value: 15, reason: .textInImage) }
        }
        if entry.note.contains(word) { return Score(field: .note, value: 20, reason: .note) }
        if entry.page.contains(word) { return Score(field: .note, value: 18) }
        if !entry.body.isEmpty {
            let reason = bodyReason(entry.item.kind)
            if SearchText.hasWordPrefix(entry.body, word) { return Score(field: .body, value: 16, reason: reason) }
            if word.count >= 3, entry.body.contains(word) { return Score(field: .body, value: 12, reason: reason) }
        }
        if entry.code.contains(word) { return Score(field: .code, value: 10, reason: .code) }
        return Score(field: .code, value: 0)
    }

    /// The reason chip for words in a save's body: in prompt, in code, in caption, in note, in
    /// highlights.
    private static func bodyReason(_ kind: SaveKind) -> SearchReason? {
        switch kind {
        case .prompt: .inPrompt
        case .code: .code
        case .board: .inCaption
        case .note: .note
        case .book: .inHighlights
        default: nil
        }
    }

    /// A hex code matches colours within `ColourCloseness.matchDistance`, scored 90 for the
    /// same colour down to 50; a colour word scores 40 to 80 by how well and how much it fits.
    private static func colourScore(_ word: QueryWord, in visual: Visual) -> Score? {
        if let target = word.hex {
            var best: (weighted: Double, distance: Double, hex: String)?
            for colour in visual.colours {
                let distance = colour.lab.distance(to: target)
                guard distance <= ColourCloseness.matchDistance else { continue }
                let weighted = (1 - distance / ColourCloseness.matchDistance) * (0.85 + 0.15 * colour.prominence)
                if weighted > (best?.weighted ?? -1) { best = (weighted, distance, colour.hex) }
            }
            guard let best else { return nil }
            return Score(field: .colour, value: 50 + 40 * best.weighted,
                         reason: .colour(percent: ColourCloseness.percent(distance: best.distance), hex: best.hex))
        }
        guard let colourWord = word.colourWord else { return nil }
        switch colourWord.test {
        case .theme(let lightness):
            guard let share = visual.share(lightness: lightness), share >= 0.4 else { return nil }
            let swatch = visual.colours.filter { lightness.contains($0.lab.l) }.max { $0.prominence < $1.prominence }
            return Score(field: .colour, value: 40 + 40 * share,
                         reason: .colour(percent: Int((share * 100).rounded()), hex: swatch?.hex ?? ""))
        case .monochrome:
            guard !visual.colours.isEmpty else { return nil }
            let measured = visual.colours.filter { $0.source == .image && $0.coverage != nil }
            let pool = measured.isEmpty ? visual.colours : measured
            let total = pool.reduce(0) { $0 + ($1.coverage ?? 1) }
            let colourful = pool.filter { $0.lab.chroma > 0.04 }.reduce(0) { $0 + ($1.coverage ?? 1) } / max(total, 0.0001)
            guard colourful <= 0.08 else { return nil }
            let fit = 1 - colourful * 3
            return Score(field: .colour, value: 40 + 40 * fit,
                         reason: .colour(percent: Int((fit * 100).rounded()), hex: pool.max { $0.prominence < $1.prominence }?.hex ?? ""))
        default:
            var best: (value: Double, hex: String)?
            for colour in visual.colours {
                guard let fit = colourWord.fit(colour.lab), fit > 0 else { continue }
                let value = fit * (0.55 + 0.45 * colour.prominence)
                if value > (best?.value ?? 0) { best = (value, colour.hex) }
            }
            guard let best, best.value >= 0.35 else { return nil }
            return Score(field: .colour, value: 40 + 40 * best.value,
                         reason: .colour(percent: Int((best.value * 100).rounded()), hex: best.hex))
        }
    }

    /// A family name scores 70 (a word of it) or 62 (the start of one); a weight such as
    /// `600` or `semibold` scores 45 when one of the save's fonts is set in it.
    private static func fontScore(_ word: QueryWord, in visual: Visual, weights: [Int]) -> Score? {
        guard !visual.fonts.isEmpty else { return nil }
        func reason(_ font: DerivedFont) -> SearchReason {
            .font(family: font.family, weight: weights.first(where: font.weights.contains) ?? font.weights.first)
        }
        if let weight = word.weight, let font = visual.fonts.first(where: { $0.weights.contains(weight) }) {
            return Score(field: .font, value: 45, reason: .font(family: font.family, weight: weight))
        }
        var best: Score?
        for font in visual.fonts {
            let keyWords = font.key.split(separator: " ")
            if keyWords.contains(where: { $0 == word.text }) {
                return Score(field: .font, value: 70, reason: reason(font))
            }
            if best == nil, word.text.count >= 2, keyWords.contains(where: { $0.hasPrefix(word.text) }) {
                best = Score(field: .font, value: 62, reason: reason(font))
            }
        }
        return best
    }
}

/// Why a save matched, shown as a small chip next to it.
public enum SearchReason: Hashable, Sendable {
    /// A close colour (`colour 96%`), with the save's colour that matched.
    case colour(percent: Int, hex: String)
    /// A font it uses (`font Inter 600`).
    case font(family: String, weight: Int?)
    /// Words read in its picture.
    case textInImage
    /// Words in its code.
    case code
    /// Words in a prompt's text or settings.
    case inPrompt
    /// Words in a board's captions.
    case inCaption
    /// Words in its note.
    case note
    /// Words in a book's highlights or the notes on them.
    case inHighlights
    /// A book's author.
    case author
    /// It looks like another save: "nearly the same", "looks alike" or "a bit alike".
    case looksAlike(percent: Int)

    public var label: String {
        switch self {
        case .colour(let percent, _): "colour \(percent)%"
        case .font(let family, let weight): weight.map { "font \(family) \($0)" } ?? "font \(family)"
        case .textInImage: "text in image"
        case .code: "in code"
        case .inPrompt: "in prompt"
        case .inCaption: "in caption"
        case .note: "in note"
        case .inHighlights: "in highlights"
        case .author: "by author"
        case .looksAlike(let percent): percent >= 90 ? "nearly the same" : percent >= 45 ? "looks alike" : "a bit alike"
        }
    }

    /// The matched colour, for the dot in the chip.
    public var hex: String? {
        if case .colour(_, let hex) = self, !hex.isEmpty { return hex }
        return nil
    }
}

public struct SearchHit: Sendable, Identifiable, Hashable {
    public var item: SavedItem
    public var score: Int
    /// The field that matched best.
    public var field: SearchIndex.Field
    /// Why it matched, when the field alone does not say (colour, font, text in image).
    public var reason: SearchReason?
    public var id: String { item.id }

    public init(item: SavedItem, score: Int, field: SearchIndex.Field, reason: SearchReason? = nil) {
        self.item = item
        self.score = score
        self.field = field
        self.reason = reason
    }
}

public enum SearchText {
    /// Lowercase, no accents.
    public static func normalise(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func words(_ query: String) -> [String] {
        normalise(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    static func hasWordPrefix(_ text: String, _ word: String) -> Bool {
        if text.hasPrefix(word) { return true }
        return text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0.hasPrefix(word) }
    }

    /// Ranges of `text` that match words of the query, for bold matched letters.
    public static func matchRanges(in text: String, query: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        for word in words(query) {
            var start = text.startIndex
            while start < text.endIndex,
                  let range = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
                ranges.append(range)
                start = range.upperBound
            }
        }
        return ranges.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// The colour when the whole query is one hex code, as `#RRGGBB`.
    public static func colourQuery(_ query: String) -> String? {
        let words = words(query)
        guard words.count == 1, let word = words.first else { return nil }
        if word.hasPrefix("#"), let hex = OKLab.canonicalHex(word) { return hex }
        return nil
    }
}
