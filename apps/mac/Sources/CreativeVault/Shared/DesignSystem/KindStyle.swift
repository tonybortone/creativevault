import CreativeVaultCore
import SwiftUI

/// Kind colours from the Library kit: Section blue, Animation purple, Image green,
/// Icon orange, Font indigo, Colour pink, Link teal, Post yellow. Prompt, Code and Board reuse
/// Post's, Section's and Image's tones; a note is yellow too, like a note on paper, and a book
/// orange, like Icon.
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
        // No new accent: Post's yellow, Section's blue and Image's green. The icon tells them apart.
        case .prompt: .yellow
        case .code: .blue
        case .board: .green
        case .note: .yellow
        case .book: .orange
        case .unknown: .neutral
        }
    }

    var icon: AppIcon {
        switch self {
        case .section: .layout
        case .page: .fileText
        case .motion: .play
        case .image: .image
        case .icon: .shapes
        case .font: .textAa
        case .colours: .drop
        case .link: .link
        case .post: .chatText
        case .video: .videoCamera
        // A prompt is what is said to an AI chat; the note icon is the note's own.
        case .prompt: .chatCenteredText
        case .code: .code
        case .board: .squaresFour
        case .note: .note
        case .book: .bookOpen
        case .unknown: .square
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
