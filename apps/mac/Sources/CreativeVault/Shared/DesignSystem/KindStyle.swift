import CreativeVaultCore
import SwiftUI

/// Kind colours from the Library kit: Section blue, Animation purple, Image green,
/// Icon orange, Font indigo, Colour pink, Link teal, Post yellow.
extension SaveKind {
    var tones: AccentTones {
        switch self {
        case .section, .page: .blue
        case .motion: .purple
        case .image: .green
        case .icon: .orange
        case .font: .indigo
        case .colours: .pink
        case .link: .teal
        case .post: .yellow
        case .video: .red
        case .unknown: .neutral
        }
    }

    var symbol: String {
        switch self {
        case .section: "rectangle.split.2x1"
        case .page: "doc.richtext"
        case .motion: "play"
        case .image: "photo"
        case .icon: "square.on.circle"
        case .font: "textformat"
        case .colours: "drop"
        case .link: "link"
        case .post: "text.bubble"
        case .video: "video"
        case .unknown: "square"
        }
    }
}

extension SpaceColour {
    var tones: AccentTones {
        switch self {
        case .blue: .blue
        case .pink: .pink
        case .green: .green
        case .orange: .orange
        case .purple: .purple
        case .teal: .teal
        case .yellow: .yellow
        case .red: .red
        case .indigo: .indigo
        case .other: .neutral
        }
    }
}

extension AppConfig.Theme {
    var appearance: NSAppearance? {
        switch self {
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        case .auto: nil
        }
    }

    var title: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        case .auto: "Auto"
        }
    }
}
