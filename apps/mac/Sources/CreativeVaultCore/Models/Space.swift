import Foundation

/// Folder colours for spaces, like Finder tags: only the nine accent names in
/// `packages/tokens` (docs/messaging.md, listSpaces).
public enum SpaceColour: Codable, CaseIterable, Sendable, Hashable {
    case blue, pink, green, orange, purple, teal, yellow, red, indigo
    /// Any other name (a newer app's, or the old `grey`): kept as written, shown as neutral.
    case other(String)

    /// The colours the app offers and writes.
    public static let allCases: [SpaceColour] = [.blue, .pink, .green, .orange, .purple, .teal, .yellow, .red, .indigo]

    /// Shown where a space has no colour of its own.
    public static let neutral = SpaceColour.other("")

    public init(rawValue: String) {
        let name = rawValue.lowercased()
        self = Self.allCases.first { $0.rawValue == name } ?? .other(rawValue)
    }

    public var rawValue: String {
        switch self {
        case .blue: "blue"
        case .pink: "pink"
        case .green: "green"
        case .orange: "orange"
        case .purple: "purple"
        case .teal: "teal"
        case .yellow: "yellow"
        case .red: "red"
        case .indigo: "indigo"
        case .other(let name): name
        }
    }

    public var displayName: String {
        if case .other = self { return "Neutral" }
        return rawValue.capitalized
    }

    public init(from decoder: Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    /// The colour a new space gets, cycling through the palette.
    public static func next(after used: [SpaceColour]) -> SpaceColour {
        let order: [SpaceColour] = [.blue, .pink, .green, .orange, .purple, .teal, .yellow, .indigo, .red]
        for colour in order where !used.contains(colour) { return colour }
        return order[used.count % order.count]
    }
}

/// The `space.json` file: name, colour, created.
public struct SpaceInfo: Codable, Hashable, Sendable {
    public var name: String
    public var colour: SpaceColour
    public var created: Date
    /// Pinned spaces sit at the top of the sidebar. Optional, written only when true.
    public var pinned: Bool

    public init(name: String, colour: SpaceColour, created: Date, pinned: Bool = false) {
        self.name = name
        self.colour = colour
        self.created = created
        self.pinned = pinned
    }

    enum CodingKeys: String, CodingKey { case name, colour, created, pinned }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        colour = try c.decodeIfPresent(SpaceColour.self, forKey: .colour) ?? .blue
        let created = try c.decodeIfPresent(String.self, forKey: .created)
        self.created = created.flatMap(ISODate.parse) ?? Date(timeIntervalSince1970: 0)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(colour, forKey: .colour)
        try c.encode(ISODate.format(created), forKey: .created)
        if pinned { try c.encode(true, forKey: .pinned) }
    }
}

/// A space as the app sees it: its folder plus what is inside.
public struct Space: Hashable, Sendable, Identifiable {
    /// Folder name inside `spaces/`. This is what `save.space` refers to.
    public var folder: String
    public var info: SpaceInfo
    public var url: URL
    /// Saves in the space, including those in its folders.
    public var saveCount: Int
    /// Folders inside the space (one level), with how many saves each holds.
    public var folders: [SpaceFolder]

    public var id: String { folder }
    public var name: String { info.name }
    public var colour: SpaceColour { info.colour }

    public init(folder: String, info: SpaceInfo, url: URL, saveCount: Int = 0, folders: [SpaceFolder] = []) {
        self.folder = folder
        self.info = info
        self.url = url
        self.saveCount = saveCount
        self.folders = folders
    }
}

/// A folder inside a space, for example `spaces/inspiration/heroes/`.
public struct SpaceFolder: Hashable, Sendable, Identifiable {
    public var name: String
    public var saveCount: Int
    public var id: String { name }

    public init(name: String, saveCount: Int) {
        self.name = name
        self.saveCount = saveCount
    }

    /// Folder names are shown with a capital first letter.
    public var displayName: String {
        let spaced = name.replacingOccurrences(of: "-", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }
}
