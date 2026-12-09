import AppKit
import SwiftUI

// Text styles, radii, shadows and motion from packages/tokens/tokens.json.
// Colours come from Theme.swift, generated from the same file.

/// Text styles from the Figma file (SF Pro, Geist Mono for numbers and code).
enum TextStyle {
    case display, title, headline, body, callout, label, labelRegular, caption, micro, mono

    var size: CGFloat {
        switch self {
        case .display: 72
        case .title: 32
        case .headline: 22
        case .body: 17
        case .callout: 15
        case .label, .labelRegular: 14
        case .caption, .mono: 13
        case .micro: 12
        }
    }

    var weight: Font.Weight {
        switch self {
        case .display, .title: .bold
        case .headline: .semibold
        case .body, .labelRegular: .regular
        case .callout, .label, .caption, .micro, .mono: .medium
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .display: 1.05
        case .title: 1.15
        case .headline: 1.2
        case .body, .label, .labelRegular, .mono: 1.4
        case .callout, .caption: 1.3
        case .micro: 1.5
        }
    }

    /// Letter spacing in points.
    var tracking: CGFloat {
        switch self {
        case .display: -0.02 * size
        case .title: -0.01 * size
        case .headline: -0.005 * size
        default: 0
        }
    }

    var font: Font {
        if self == .mono { return CVFonts.mono(size: size) }
        return .system(size: size, weight: weight)
    }
}

enum CVFonts {
    /// Geist Mono when it is installed, else SF Mono.
    static func mono(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        if NSFont(name: "GeistMono-Medium", size: size) != nil || NSFont(name: "Geist Mono", size: size) != nil {
            return .custom("Geist Mono", size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }

    /// SF Mono, the system's own monospaced face, always. Every code surface of a code save
    /// uses it: the card excerpt, the highlighted code and the code detail.
    static func systemMono(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension View {
    /// Applies a Figma text style: font, tracking and line height.
    func textStyle(_ style: TextStyle) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .lineSpacing(max(0, style.size * (style.lineHeight - 1.2)))
    }
}

enum Radius {
    static let control: CGFloat = 12
    static let card: CGFloat = 20
    static let window: CGFloat = 12
    static let panel: CGFloat = 14
    static let pill: CGFloat = 999
    /// A save's picture, which is the card itself, and every frame that holds a picture or a
    /// group of settings. Rounded on all four corners.
    static let tile: CGFloat = 16
}

enum Shadows {
    /// `0 1px 2px rgba(0, 0, 0, 0.06)`
    static let hairlineColor = Color.black.opacity(0.06)
    /// `0 1px 2px rgba(0, 0, 0, 0.04)` plus a 1 px ring.
    static let panelColor = Color.black.opacity(0.04)
    /// Floating buttons on previews and menus.
    static let floatColor = Color.black.opacity(0.12)
    /// `0 12px 40px rgba(0, 0, 0, 0.12)`: toasts and the selection bar, which float over a page.
    static let liftColor = Color.black.opacity(0.12)
    /// `0 20px 64px rgba(0, 0, 0, 0.18)`: dialogs and the command palette. Wide and soft, so
    /// they read as lifted without a hard edge under them.
    static let dialogColor = Color.black.opacity(0.18)
    /// Dim behind dialogs, over a blur of the window (`OverlayHost`).
    static let dim = Color.black.opacity(0.22)
    /// Under a card's picture, where it sits on its blurred copy.
    static let artColor = Color.black.opacity(0.4)
}

extension View {
    func hairlineShadow() -> some View { shadow(color: Shadows.hairlineColor, radius: 1, x: 0, y: 1) }
    func floatShadow() -> some View { shadow(color: Shadows.floatColor, radius: 4, x: 0, y: 2) }
    func liftShadow() -> some View { shadow(color: Shadows.liftColor, radius: 20, x: 0, y: 12) }
    func dialogShadow() -> some View { shadow(color: Shadows.dialogColor, radius: 32, x: 0, y: 20) }

    /// A 1 pt ring just inside the edge of `shape`, in place of a border: a picture or a
    /// raised surface keeps a clean edge on any page, in light and in dark, with no line drawn
    /// around it. Never takes clicks.
    func ring<S: InsettableShape>(_ shape: S, _ color: Color = Theme.lineRing) -> some View {
        overlay(shape.strokeBorder(color, lineWidth: 1).allowsHitTesting(false))
    }
}

/// Springs at stiffness 300, damping 30. Reduced motion swaps travel for a 120 ms fade.
/// Every animation in the app comes from here.
enum Motion {
    static let spring = Animation.interpolatingSpring(mass: 1, stiffness: 300, damping: 30)
    static let fade = Animation.easeOut(duration: 0.12)

    /// Set by `--reduce-motion`, so the reduced path can be checked without changing macOS.
    nonisolated(unsafe) static var forcedReduce = false

    /// Reduce motion from macOS, or forced for testing.
    static var reduceMotion: Bool { forcedReduce || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func animation(_ reduceMotion: Bool) -> Animation { reduceMotion ? fade : spring }

    /// How a new save arrives in the grid: a small spring up from 92 percent, or a fade.
    static func arrival(_ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity)
    }

    // Every motion below returns a plain fade, or no travel, under Reduce motion, so a call
    // site cannot forget to check.

    /// Dialogs, the palette and the drop zone appear in place, like macOS alerts and
    /// Spotlight: a slight scale from `anchor` with a fade, and a quicker close.
    static func present(_ anchor: UnitPoint, _ reduceMotion: Bool, from scale: CGFloat = 0.96) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: scale, anchor: anchor).combined(with: .opacity),
            removal: .scale(scale: 0.98, anchor: anchor).combined(with: .opacity).animation(fade)
        )
    }

    /// Grid, List and Stack swap: a crossfade with a 0.985 scale, no morph.
    static func swap(_ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.985, anchor: .top))
    }

    /// Previous and next save in the detail: 24 pt in the direction of travel, with a fade.
    static func slide(forward: Bool, _ reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .offset(x: forward ? 24 : -24).combined(with: .opacity),
            removal: .offset(x: forward ? -24 : 24).combined(with: .opacity)
        )
    }

    /// A toast rises 16 pt into place from 96 percent; it leaves with a quick fade.
    static func toast(_ reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .offset(y: 16).combined(with: .scale(scale: 0.96, anchor: .bottom)).combined(with: .opacity),
            removal: .scale(scale: 0.96, anchor: .bottom).combined(with: .opacity).animation(fade)
        )
    }

    /// How far a hovered card lifts.
    static func liftOffset(active: Bool, _ reduceMotion: Bool) -> CGFloat {
        active && !reduceMotion ? -2 : 0
    }

    /// How much a hovered card grows. The whole card scales, never the picture inside it,
    /// so the preview is not resampled.
    static func liftScale(active: Bool, _ reduceMotion: Bool) -> CGFloat {
        active && !reduceMotion ? 1.01 : 1
    }
}

/// Animates with the app spring, or a short fade when Reduce motion is on.
func withCVAnimation<Result>(_ reduceMotion: Bool = Motion.reduceMotion, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.animation(reduceMotion), body)
}

private struct CVReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

private struct HeroNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

private struct SidebarNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

private struct OnCardSurfaceKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Reduce motion as the app applies it: macOS, or `--reduce-motion`. Set once at the root.
    var cvReduceMotion: Bool {
        get { self[CVReduceMotionKey.self] }
        set { self[CVReduceMotionKey.self] = newValue }
    }

    /// Shared by a save's card and its detail view, so opening grows from the card.
    var heroNamespace: Namespace.ID? {
        get { self[HeroNamespaceKey.self] }
        set { self[HeroNamespaceKey.self] = newValue }
    }

    /// True inside a group that sits on `surfaceCard` (a settings card, an inspector group):
    /// controls there take `fillControlOnCard`, so a grey pill never vanishes on a grey card.
    var onCardSurface: Bool {
        get { self[OnCardSurfaceKey.self] }
        set { self[OnCardSurfaceKey.self] = newValue }
    }

    /// Shared by the sidebar rows, so the selection slides from row to row.
    var sidebarNamespace: Namespace.ID? {
        get { self[SidebarNamespaceKey.self] }
        set { self[SidebarNamespaceKey.self] = newValue }
    }
}

extension View {
    /// Links a save's card and its detail view for the open and close animation.
    /// `isSource` false lets a view follow the one that is: the grid's card follows the
    /// open detail, and becomes the source again on Back, so it animates home.
    func heroGeometry(_ id: String, isSource: Bool = true, enabled: Bool = true) -> some View {
        modifier(HeroGeometryModifier(id: id, isSource: isSource, enabled: enabled))
    }

    /// The sidebar's selected row background, which slides between rows.
    func sidebarSelectionGeometry() -> some View {
        modifier(SidebarSelectionModifier())
    }
}

private struct HeroGeometryModifier: ViewModifier {
    @Environment(\.heroNamespace) private var namespace
    @Environment(\.cvReduceMotion) private var reduceMotion
    let id: String
    var isSource = true
    /// False where another view of the same save takes the flight (a book's cover inside its
    /// card's picture).
    var enabled = true
    func body(content: Content) -> some View {
        if enabled, let namespace, !reduceMotion {
            content.matchedGeometryEffect(id: "hero-\(id)", in: namespace, isSource: isSource)
        } else {
            content
        }
    }
}

private struct SidebarSelectionModifier: ViewModifier {
    @Environment(\.sidebarNamespace) private var namespace
    @Environment(\.cvReduceMotion) private var reduceMotion
    /// Under Reduce motion the highlight crossfades between rows instead of sliding.
    func body(content: Content) -> some View {
        if let namespace, !reduceMotion {
            content.matchedGeometryEffect(id: "sidebar-selection", in: namespace)
        } else {
            content
        }
    }
}

extension View {
    func cvAnimation<V: Equatable>(value: V) -> some View {
        modifier(CVAnimationModifier(value: value))
    }

    /// A transition that travels with the spring, or only fades when Reduce motion is on.
    func cvTransition(_ edge: Edge = .bottom) -> some View {
        modifier(CVTransitionModifier(edge: edge))
    }
}

private struct CVAnimationModifier<V: Equatable>: ViewModifier {
    @Environment(\.cvReduceMotion) private var reduceMotion
    let value: V
    func body(content: Content) -> some View {
        content.animation(Motion.animation(reduceMotion), value: value)
    }
}

private struct CVTransitionModifier: ViewModifier {
    @Environment(\.cvReduceMotion) private var reduceMotion
    let edge: Edge
    /// Small elements appear in place from the side they belong to, never travelling their
    /// own height across the panel.
    func body(content: Content) -> some View {
        let anchor: UnitPoint = switch edge {
        case .top: .top
        case .bottom: .bottom
        case .leading: .leading
        case .trailing: .trailing
        }
        content.transition(Motion.present(anchor, reduceMotion))
    }
}

// MARK: Derived colours

/// Pairs of existing theme values for surfaces that stay dark in both modes.
extension Theme {
    /// Text on `surfaceToast`: `textOnInverse` (light) and `textPrimary` (dark).
    static let textOnToast = Color(light: (1.0000, 1.0000, 1.0000), dark: (0.9608, 0.9608, 0.9608))
    /// Links on `surfaceToast`: `accentBlueSoft` (light) in both modes, since the toast stays dark.
    static let toastLink = Color(light: (0.6980, 0.8431, 1.0000), dark: (0.6980, 0.8431, 1.0000))
    /// The white of the app icon, the same in both modes.
    static let markWhite = Color(light: (1.0000, 1.0000, 1.0000), dark: (1.0000, 1.0000, 1.0000))
    /// Text on a light colour swatch, the same in both modes.
    static let markBlack = Color(light: (0.0000, 0.0000, 0.0000), dark: (0.0000, 0.0000, 0.0000))

    /// The fill of a control that is not pressed (a secondary pill, a filter chip, the view
    /// switch, a round icon button): `surfaceCard` (light) and `surfaceControl` (dark), one
    /// step off the page in each mode. Controls are told apart by their fill, never by an outline.
    static let fillControl = Color(light: (0.9608, 0.9608, 0.9608), dark: (0.1725, 0.1725, 0.1725))
    /// The same control inside a group on `surfaceCard` (`onCardSurface`): `surfacePage`
    /// (light) and `surfaceControl` (dark).
    static let fillControlOnCard = Color(light: (1.0000, 1.0000, 1.0000), dark: (0.1725, 0.1725, 0.1725))
    /// The same control under the pointer or keyboard focus: `surfaceControl` (light) and
    /// `lineStrong` (dark), one step further.
    static let fillControlHover = Color(light: (0.8980, 0.8980, 0.8980), dark: (0.2275, 0.2275, 0.2275))
    /// The chosen segment of a switch that sits on `fillControl`: `surfacePage` (light) and
    /// `lineStrong` (dark), so it stands out from its track in both modes.
    static let fillSegment = Color(light: (1.0000, 1.0000, 1.0000), dark: (0.2275, 0.2275, 0.2275))

    /// The ring at the edge of a picture, a tile or a floating surface (`View.ring`):
    /// `textPrimary` at 6 percent in light and 8 percent in dark. Quieter than `lineHairline`
    /// and it follows whatever it sits on, so a picture never gets a grey frame.
    static let lineRing = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.9608, green: 0.9608, blue: 0.9608, alpha: 0.08)
            : NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.06)
    })
}

// MARK: Accent colours

/// The four tones of every Apple accent in the theme: solid, text, soft, tint.
struct AccentTones {
    let solid: Color
    let text: Color
    let soft: Color
    let tint: Color

    static let blue = AccentTones(solid: Theme.accentBlueSolid, text: Theme.accentBlueText, soft: Theme.accentBlueSoft, tint: Theme.accentBlueTint)
    static let green = AccentTones(solid: Theme.accentGreenSolid, text: Theme.accentGreenText, soft: Theme.accentGreenSoft, tint: Theme.accentGreenTint)
    static let orange = AccentTones(solid: Theme.accentOrangeSolid, text: Theme.accentOrangeText, soft: Theme.accentOrangeSoft, tint: Theme.accentOrangeTint)
    static let pink = AccentTones(solid: Theme.accentPinkSolid, text: Theme.accentPinkText, soft: Theme.accentPinkSoft, tint: Theme.accentPinkTint)
    static let purple = AccentTones(solid: Theme.accentPurpleSolid, text: Theme.accentPurpleText, soft: Theme.accentPurpleSoft, tint: Theme.accentPurpleTint)
    static let red = AccentTones(solid: Theme.accentRedSolid, text: Theme.accentRedText, soft: Theme.accentRedSoft, tint: Theme.accentRedTint)
    static let teal = AccentTones(solid: Theme.accentTealSolid, text: Theme.accentTealText, soft: Theme.accentTealSoft, tint: Theme.accentTealTint)
    static let yellow = AccentTones(solid: Theme.accentYellowSolid, text: Theme.accentYellowText, soft: Theme.accentYellowSoft, tint: Theme.accentYellowTint)
    static let indigo = AccentTones(solid: Theme.accentIndigoSolid, text: Theme.accentIndigoText, soft: Theme.accentIndigoSoft, tint: Theme.accentIndigoTint)
    /// For a space or kind without an accent of its own.
    static let neutral = AccentTones(solid: Theme.textTertiary, text: Theme.textSecondary, soft: Theme.lineStrong, tint: Theme.surfaceCard)
}

// MARK: State

/// SwiftUI's `State` property wrapper.
/// The macOS 27 SDK turns `@State` into a macro whose plugin ships only with Xcode,
/// so the Command Line Tools can't expand it. The property wrapper type itself is unchanged,
/// and an alias makes the compiler use it directly. Swap back to `@State` once the app
/// builds with Xcode.
typealias ViewState<Value> = SwiftUI.State<Value>
