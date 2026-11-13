import Foundation

/// What a save is. Matches `kind` in `schema/save.schema.json`.
public enum SaveKind: String, Codable, CaseIterable, Sendable, Hashable {
    case section, image, icon, font, colours, link, page, motion, post, video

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
        }
    }

    /// Posts and videos live on the Content page.
    public var isContent: Bool { self == .post || self == .video }
}

/// The kinds filter above the library grid and list.
public enum KindFilter: String, CaseIterable, Identifiable, Sendable, Hashable {
    case all, sections, animations, images, icons, fonts, colours

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: "All"
        case .sections: "Sections"
        case .animations: "Animations"
        case .images: "Images"
        case .icons: "Icons"
        case .fonts: "Fonts"
        case .colours: "Colours"
        }
    }

    public func matches(_ kind: SaveKind) -> Bool {
        switch self {
        case .all: true
        case .sections: kind == .section || kind == .page
        case .animations: kind == .motion
        case .images: kind == .image
        case .icons: kind == .icon
        case .fonts: kind == .font
        case .colours: kind == .colours
        }
    }
}
