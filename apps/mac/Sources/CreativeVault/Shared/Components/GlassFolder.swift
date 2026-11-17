import AppKit
import CreativeVaultCore
import SwiftUI

/// The big folder drawing for a space or a folder (NOTES/glass-folders-mockup.html): a dark back
/// panel tinted with the space colour, the three newest saves peeking out as tilted sheets, and a
/// frosted front flap in the space colour with a tab at the top left. Drawn on a 210 by 168
/// design grid and scaled to the width it is given.
///
/// Hovering raises the sheets a little; a drop target raises them more and opens the flap.
/// Reduced motion: nothing moves, a drop target rings the flap instead.
struct GlassFolder: View {
    let colour: SpaceColour
    /// The newest saves first. Fewer than three leaves plain sheets in the free places.
    let peek: [SavedItem]
    var raised = false
    var open = false
    @Environment(\.cvReduceMotion) private var reduceMotion

    static let size = CGSize(width: 210, height: 168)

    /// Where each sheet sits, back to front, on the design grid: left edge, top, tilt, and how
    /// far it rises when hovered.
    private static let sheets: [(x: CGFloat, y: CGFloat, angle: Double, rise: CGFloat)] = [
        (30, 6, -8, 14), (62, 2, -1, 18), (96, 10, 7, 12),
    ]
    private static let sheetSize = CGSize(width: 96, height: 116)

    var body: some View {
        GeometryReader { proxy in
            drawing
                .frame(width: Self.size.width, height: Self.size.height)
                .scaleEffect(proxy.size.width / Self.size.width, anchor: .topLeading)
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var moves: Bool { !reduceMotion }

    private var drawing: some View {
        let glass = GlassColours(colour)
        return ZStack(alignment: .topLeading) {
            // The back: dark, with a breath of the colour, and a soft coloured shadow.
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [glass.backTop, glass.backBottom], startPoint: .top, endPoint: .bottom))
                .shadow(color: glass.shadow, radius: 12, y: 14)
                .frame(width: 182, height: 144)
                .offset(x: 14, y: 18)
            // The sheets, back to front: the newest save is the front one.
            ForEach(0..<3, id: \.self) { slot in
                let item = Self.item(forSlot: slot, in: peek)
                let place = Self.sheets[slot]
                GlassFolderSheet(item: item)
                    .frame(width: Self.sheetSize.width, height: Self.sheetSize.height)
                    .rotationEffect(.degrees(place.angle))
                    .offset(x: place.x, y: place.y - (moves ? lift(place.rise) : 0))
            }
            // The front flap: frosted glass in the colour, a light top edge, a sheen.
            GlassFlap(glass: glass, ringed: open && !moves)
                .frame(width: 202, height: 112)
                .scaleEffect(x: 1, y: open && moves ? 0.86 : 1, anchor: .bottom)
                .offset(x: 4, y: 56)
        }
        .offset(y: raised && moves ? -3 : 0)
        .animation(Motion.animation(reduceMotion), value: raised)
        .animation(Motion.animation(reduceMotion), value: open)
    }

    /// How far a sheet rises: its own amount on hover, a third more over a drop target.
    private func lift(_ rise: CGFloat) -> CGFloat {
        open ? rise * 1.35 : raised ? rise : 0
    }

    /// Slot 2 (front) holds the newest save, slot 1 the next, slot 0 the third.
    static func item(forSlot slot: Int, in peek: [SavedItem]) -> SavedItem? {
        let index = 2 - slot
        return index < peek.count ? peek[index] : nil
    }
}

/// One sheet peeking out of a glass folder: a save's own picture (a section, a prompt's first
/// lines, code in its colours) on white paper, or a plain sheet with grey lines.
private struct GlassFolderSheet: View {
    let item: SavedItem?

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white)
            .overlay {
                if let item {
                    // Drawn at twice the size, then halved, so text sits at sheet scale.
                    SaveArtboard(item: item)
                        .frame(width: 192, height: 232)
                        .scaleEffect(0.5)
                        .frame(width: 96, height: 116)
                } else {
                    BlankSheetLines()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            // Paper stays paper in Dark Mode.
            .environment(\.colorScheme, .light)
            .shadow(color: .black.opacity(0.18), radius: 7, y: 6)
    }
}

/// A title bar and a few lines, in a soft grey.
private struct BlankSheetLines: View {
    private static let grey = Color(red: 0.80, green: 0.80, blue: 0.85)
    private static let lines: [CGFloat] = [0.78, 0.62, 0.70, 0.52, 0.66]

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width - 20
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Self.grey).frame(width: w * 0.86, height: 7)
                    .padding(.bottom, 4)
                ForEach(Array(Self.lines.enumerated()), id: \.offset) { _, share in
                    Capsule().fill(Self.grey.opacity(0.8)).frame(width: w * share, height: 5)
                }
            }
            .padding(10)
        }
    }
}

/// The front flap: real background blur, then the colour, lighter at the top and deeper at the
/// bottom, a light top edge, a sheen from the top left, and a darker bottom.
private struct GlassFlap: View {
    let glass: GlassColours
    var ringed = false

    var body: some View {
        let shape = GlassFlapShape()
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(LinearGradient(colors: [glass.frontTop, glass.frontBottom], startPoint: .top, endPoint: .bottom))
            shape.fill(LinearGradient(stops: [
                .init(color: .white.opacity(0.28), location: 0),
                .init(color: .white.opacity(0), location: 0.38),
            ], startPoint: UnitPoint(x: 0, y: 0.1), endPoint: UnitPoint(x: 0.75, y: 0.9)))
            shape.fill(LinearGradient(stops: [
                .init(color: .black.opacity(0), location: 0.7),
                .init(color: .black.opacity(0.22), location: 1),
            ], startPoint: .top, endPoint: .bottom))
            shape.stroke(LinearGradient(stops: [
                .init(color: .white.opacity(0.6), location: 0),
                .init(color: .white.opacity(0), location: 0.22),
            ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            if ringed {
                shape.stroke(glass.ring, lineWidth: 2.5)
            }
        }
    }
}

/// The flap's outline on a 202 by 112 grid: a tab at the top left that steps down at 102 to 112,
/// then the body, with round corners (the mockup's clip path).
struct GlassFlapShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 202, sy = rect.height / 112
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(0, 18))
        path.addQuadCurve(to: p(18, 0), control: p(0, 0))
        path.addLine(to: p(86, 0))
        path.addQuadCurve(to: p(102, 7), control: p(96, 0))
        path.addLine(to: p(112, 18))
        path.addLine(to: p(184, 18))
        path.addQuadCurve(to: p(202, 36), control: p(202, 18))
        path.addLine(to: p(202, 94))
        path.addQuadCurve(to: p(184, 112), control: p(202, 112))
        path.addLine(to: p(18, 112))
        path.addQuadCurve(to: p(0, 94), control: p(0, 112))
        path.closeSubpath()
        return path
    }
}

/// A space colour mixed for the glass folder, as the mockup mixes it, in Light and Dark Mode.
struct GlassColours {
    let backTop: Color
    let backBottom: Color
    let frontTop: Color
    let frontBottom: Color
    let shadow: Color
    let ring: Color

    init(_ colour: SpaceColour) {
        let base = colour.tones.solid
        backTop = base.glassMix(with: (0.106, 0.102, 0.125), share: 0.70)
        backBottom = base.glassMix(with: (0.059, 0.055, 0.071), share: 0.82)
        // Lighter than the mockup's numbers: macOS's material is already a light veil, so less
        // colour on top lets the blurred sheets show through, as in the reference.
        frontTop = base.glassMix(with: (1, 1, 1), share: 0.31).opacity(0.58)
        frontBottom = base.glassMix(with: (0.078, 0.078, 0.102), share: 0.19).opacity(0.78)
        shadow = base.opacity(0.45)
        ring = base
    }
}

private extension Color {
    /// This colour with `share` of an sRGB colour mixed in, resolved for each appearance.
    func glassMix(with other: (CGFloat, CGFloat, CGFloat), share: CGFloat) -> Color {
        let base = NSColor(self)
        let mix = NSColor(srgbRed: other.0, green: other.1, blue: other.2, alpha: 1)
        return Color(nsColor: NSColor(name: nil) { appearance in
            var result = mix
            appearance.performAsCurrentDrawingAppearance {
                let resolved = base.usingColorSpace(.sRGB) ?? base
                result = resolved.blended(withFraction: share, of: mix) ?? resolved
            }
            return result
        })
    }
}

/// The nine space colours as circles, the selected one ringed: the New Space dialog's picker.
struct SpaceColourSwatches: View {
    @Binding var selection: SpaceColour

    var body: some View {
        HStack(spacing: 6) {
            ForEach(SpaceColour.allCases, id: \.self) { colour in
                let selected = colour == selection
                Button {
                    selection = colour
                } label: {
                    ZStack {
                        Circle()
                            .fill(colour.tones.solid)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.08)))
                            .frame(width: 24, height: 24)
                        if selected {
                            Circle().strokeBorder(colour.tones.solid, lineWidth: 2).frame(width: 32, height: 32)
                        }
                    }
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(colour.displayName)
                .accessibilityLabel(colour.displayName)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Colour")
    }
}
