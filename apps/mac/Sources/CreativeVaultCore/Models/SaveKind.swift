import Foundation

/// What a save is. Matches `kind` in `schema/save.schema.json`.
public enum SaveKind: Codable, CaseIterable, Sendable, Hashable {
    case section, image, icon, font, colours, link, page, motion, post, video
    /// A prompt for an AI tool, a skill file, or any `.md` or `.txt`: the text sits in `files.text`.
    case prompt
    /// A code snippet: the text sits in `files.text`, the language in `code.language`.
    case code
    /// Several pictures with captions, made in the Mac app.
    case board
    /// The person's own writing, made in the Mac app: the Markdown sits in `files.text`
    /// (`note.md`). Never captured from a website.
    case note
    /// A book the person reads, added in the Mac app: its details in `save.json` (`book`), its
    /// highlights in `files.text` (`highlights.md`), its cover in `files.preview` (`cover.jpg`).
    case book
    /// A kind from a newer app or extension. Shown as a plain card and written back unchanged.
    case unknown(String)

    /// The kinds this app knows.
    public static let allCases: [SaveKind] = [.section, .image, .icon, .font, .colours, .link, .page, .motion, .post, .video, .prompt, .code, .board, .note, .book]

    /// The kinds the native host accepts from the extension, listed as `kinds` in the ping
    /// reply. Boards, notes and books are made in the Mac app only.
    public static let hostWritable: [SaveKind] = allCases.filter { !$0.isMadeInApp }

    /// Boards, notes and books: made in the Mac app, never sent by the extension.
    public var isMadeInApp: Bool { self == .board || self == .note || self == .book }

    public init(rawValue: String) {
        self = Self.allCases.first { $0.rawValue == rawValue } ?? .unknown(rawValue)
    }

    public var rawValue: String {
        switch self {
        case .section: "section"
        case .image: "image"
        case .icon: "icon"
        case .font: "font"
        case .colours: "colours"
        case .link: "link"
        case .page: "page"
        case .motion: "motion"
        case .post: "post"
        case .video: "video"
        case .prompt: "prompt"
        case .code: "code"
        case .board: "board"
        case .note: "note"
        case .book: "book"
        case .unknown(let value): value
        }
    }

    public init(from decoder: Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    /// Name shown on kind tags.
    public var displayName: String {
        switch self {
        case .section: "Section"
        case .image: "Image"
        case .icon: "Icon"
        case .font: "Font"
        case .colours: "Colour"
        case .link: "Link"
        case .page: "Page"
        case .motion: "Animation"
        case .post: "Post"
        case .video: "Video"
        case .prompt: "Prompt"
        case .code: "Code"
        case .board: "Board"
        case .note: "Note"
        case .book: "Book"
        case .unknown: "Save"
        }
    }

    /// Posts and videos live on the Content page.
    public var isContent: Bool { self == .post || self == .video }
}

/// The kinds filter above the library grid and list.
public enum KindFilter: String, CaseIterable, Identifiable, Sendable, Hashable {
    /// Declaration order is the chip order.
    case all, notes, books, sections, pages, animations, images, boards, icons, fonts, colours, prompts, code, links

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .notes: "Notes"
        case .books: "Books"
        case .sections: "Sections"
        case .pages: "Pages"
        case .animations: "Animations"
        case .images: "Images"
        case .boards: "Boards"
        case .icons: "Icons"
        case .fonts: "Fonts"
        case .colours: "Colours"
        case .prompts: "Prompts"
        case .code: "Code"
        case .links: "Links"
        }
    }

    public func matches(_ kind: SaveKind) -> Bool {
        switch self {
        case .all: true
        case .notes: kind == .note
        case .books: kind == .book
        case .sections: kind == .section
        case .pages: kind == .page
        case .animations: kind == .motion
        case .images: kind == .image
        case .boards: kind == .board
        case .icons: kind == .icon
        case .fonts: kind == .font
        case .colours: kind == .colours
        case .prompts: kind == .prompt
        case .code: kind == .code
        case .links: kind == .link
        }
    }

    /// The chips a page shows: All, then only the kinds it has saves of. A chosen chip stays
    /// while it is chosen, even with nothing left in it.
    public static func shown(counts: [KindFilter: Int], chosen: KindFilter) -> [KindFilter] {
        allCases.filter { $0 == .all || $0 == chosen || (counts[$0] ?? 0) > 0 }
    }
}
