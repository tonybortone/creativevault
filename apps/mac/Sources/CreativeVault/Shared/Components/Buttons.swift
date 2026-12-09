import CreativeVaultCore
import SwiftUI

/// Pill buttons from the Interaction kit.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, danger, quiet }
    enum Size { case regular, small, large }

    var kind: Kind = .primary
    var size: Size = .regular
    var fullWidth = false
    /// A fixed height, so every control of a toolbar lines up (`LibraryToolbar.controlHeight`).
    var height: CGFloat? = nil
    /// Icon only: a circle as wide as it is tall. Needs `height`.
    var square = false

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, kind: kind, size: size, fullWidth: fullWidth, height: height, square: square && height != nil)
    }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: PillButtonStyle.Kind
    let size: PillButtonStyle.Size
    let fullWidth: Bool
    let height: CGFloat?
    let square: Bool
    @ViewState private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.cvReduceMotion) private var reduceMotion
    @Environment(\.onCardSurface) private var onCard

    /// Hover and keyboard focus look the same (CLAUDE.md: hover actions also on focus).
    private var active: Bool { hovering || isFocused }

    var body: some View {
        configuration.label
            .font(.system(size: size == .small ? 13 : 14, weight: .medium))
            .tracking(size == .small ? 0 : -0.28)
            .lineLimit(1)
            .foregroundStyle(foreground)
            // A toolbar pill (fixed height) is a little narrower, so the words fit longer.
            .padding(.horizontal, square ? 0 : (size == .small ? 12 : (height != nil ? 14 : 16)))
            .padding(.vertical, height != nil ? 0 : (size == .small ? 6 : (size == .large ? 10 : 8)))
            .frame(width: square ? height : nil, height: height)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            // Told apart by its fill, never by an outline or a shadow.
            .background(background, in: Capsule())
            .contentShape(Capsule())
            .contentShape(.focusEffect, Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(Motion.animation(reduceMotion), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }

    private var foreground: Color {
        switch kind {
        case .primary, .danger: Theme.textOnInverse
        case .secondary: Theme.textPrimary
        case .quiet: active ? Theme.textPrimary : Theme.textSecondary
        }
    }

    private var background: Color {
        switch kind {
        case .primary: Theme.surfaceInverse.opacity(active || configuration.isPressed ? 0.82 : 1)
        case .danger: Theme.accentRedText.opacity(active || configuration.isPressed ? 0.88 : 1)
        case .secondary: active ? Theme.fillControlHover : (onCard ? Theme.fillControlOnCard : Theme.fillControl)
        case .quiet: active ? Theme.fillControl : .clear
        }
    }
}

/// Round icon buttons (more, star, open). Always has an accessibility label. `bordered` gives
/// it the control fill; `floating` is for a button over a picture: the page colour, a ring
/// and a small shadow, so it reads on any picture.
struct IconButton: View {
    let icon: AppIcon
    let label: String
    var size: CGFloat = 32
    var bordered = true
    var floating = false
    var tint: Color = Theme.textPrimary
    let action: () -> Void
    @ViewState private var hovering = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.onCardSurface) private var onCard

    var body: some View {
        Button(action: action) {
            AppIconImage(icon, size: 16)
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
                .overlay { if floating { Circle().strokeBorder(Theme.lineRing) } }
                .shadow(color: floating ? Shadows.floatColor : .clear, radius: 4, y: 2)
                .contentShape(Circle())
                .contentShape(.focusEffect, Circle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }

    private var fill: Color {
        let lit = LibraryToolbar.isHighlighted(hovering: hovering, focused: focused, enabled: isEnabled)
        if floating { return lit ? Theme.surfaceControl : Theme.surfacePage }
        if bordered { return lit ? Theme.fillControlHover : (onCard ? Theme.fillControlOnCard : Theme.fillControl) }
        return lit ? Theme.surfaceControl : .clear
    }
}

/// Text link in banners and inspectors.
struct LinkButtonStyle: ButtonStyle {
    var color: Color = Theme.accentBlueText

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(color)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// A keyboard key, for example ⌘K or ⌃ ⇧ C.
struct Kbd: View {
    /// The extension's default shortcut for the Chrome picker on a Mac (`MacCtrl+Shift+C`).
    /// People can change it in Chrome, so texts add "or the key you set in Chrome" where they can.
    static let chromePicker = "⌃ ⇧ C"

    let keys: String
    var large = false

    var body: some View {
        Text(keys)
            .font(.system(size: large ? 15 : 12, weight: .medium))
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, large ? 10 : 5)
            .padding(.vertical, large ? 5 : 1)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: large ? 8 : 6))
            .ring(RoundedRectangle(cornerRadius: large ? 8 : 6))
            .accessibilityLabel(Kbd.spoken(keys))
    }

    static func spoken(_ keys: String) -> String {
        keys.replacingOccurrences(of: "⌘", with: "Command ")
            .replacingOccurrences(of: "⌃", with: "Control ")
            .replacingOccurrences(of: "⌥", with: "Option ")
            .replacingOccurrences(of: "⇧", with: "Shift ")
            .replacingOccurrences(of: "↵", with: "Return")
    }
}
