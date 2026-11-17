import AppKit
import CreativeVaultCore
import SwiftUI

/// The small folder of a space or a folder (NOTES/glass-folder-reference.png, simplified to read
/// at 16 to 20 pt): a back in a deep shade of the space colour, two white sheets peeking out at
/// the top, and a softly shaded front flap in the space colour with a light top edge and its tab
/// at the top left. Shapes and gradients only, so it stays crisp at any scale.
struct GlassFolderIcon: View {
    let colour: SpaceColour
    var size: CGFloat = 17

    var body: some View {
        let glass = GlassIconColours(colour)
        let unit = size / 20
        ZStack {
            GlassIconBackShape()
                .fill(LinearGradient(colors: [glass.backTop, glass.backBottom], startPoint: .top, endPoint: .bottom))
            // The sheets, back one first: small tilted pages above the flap.
            sheet(width: 7.5 * unit, height: 9 * unit, angle: -12)
                .offset(x: -1.6 * unit, y: -2.6 * unit)
            sheet(width: 7.5 * unit, height: 9 * unit, angle: 9)
                .offset(x: 2.4 * unit, y: -2.2 * unit)
            GlassIconFrontShape()
                .fill(LinearGradient(colors: [glass.frontTop, glass.frontBottom], startPoint: .top, endPoint: .bottom))
                .overlay(
                    GlassIconFrontShape().stroke(LinearGradient(stops: [
                        .init(color: .white.opacity(0.75), location: 0),
                        .init(color: .white.opacity(0), location: 0.35),
                    ], startPoint: .top, endPoint: .bottom), lineWidth: max(0.5, 0.9 * unit))
                )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// A white page with a hairline, so it reads on a white sidebar too.
    private func sheet(width: CGFloat, height: CGFloat, angle: Double) -> some View {
        RoundedRectangle(cornerRadius: max(0.8, width * 0.14), style: .continuous)
            .fill(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: max(0.8, width * 0.14), style: .continuous)
                    .strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5)
            )
            .frame(width: width, height: height)
            .rotationEffect(.degrees(angle))
    }
}

/// The back on a 20 by 20 grid: the body from 4.6 down, with a tab at the top left from 3.
struct GlassIconBackShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 20
        let ox = rect.midX - 10 * s, oy = rect.midY - 10 * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var path = Path()
        path.move(to: p(1.5, 5))
        path.addQuadCurve(to: p(3.5, 3), control: p(1.5, 3))
        path.addLine(to: p(7, 3))
        path.addQuadCurve(to: p(8.6, 3.8), control: p(8, 3))
        path.addLine(to: p(9.3, 4.6))
        path.addLine(to: p(16.5, 4.6))
        path.addQuadCurve(to: p(18.5, 6.6), control: p(18.5, 4.6))
        path.addLine(to: p(18.5, 15))
        path.addQuadCurve(to: p(16.5, 17), control: p(18.5, 17))
        path.addLine(to: p(3.5, 17))
        path.addQuadCurve(to: p(1.5, 15), control: p(1.5, 17))
        path.closeSubpath()
        return path
    }
}

/// The front flap on the same grid: from 8 down, taller on the left like the reference's tab,
/// stepping down at 9 to the right.
struct GlassIconFrontShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 20
        let ox = rect.midX - 10 * s, oy = rect.midY - 10 * s
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        var path = Path()
        path.move(to: p(1.5, 9.6))
        path.addQuadCurve(to: p(3.1, 8), control: p(1.5, 8))
        path.addLine(to: p(7.6, 8))
        path.addQuadCurve(to: p(8.9, 8.6), control: p(8.4, 8))
        path.addLine(to: p(9.6, 9.4))
        path.addLine(to: p(16.9, 9.4))
        path.addQuadCurve(to: p(18.5, 11), control: p(18.5, 9.4))
        path.addLine(to: p(18.5, 15))
        path.addQuadCurve(to: p(16.5, 17), control: p(18.5, 17))
        path.addLine(to: p(3.5, 17))
        path.addQuadCurve(to: p(1.5, 15), control: p(1.5, 17))
        path.closeSubpath()
        return path
    }
}

/// A space colour mixed for the small glass folder, in Light and Dark Mode.
struct GlassIconColours {
    let backTop: Color
    let backBottom: Color
    let frontTop: Color
    let frontBottom: Color

    init(_ colour: SpaceColour) {
        let base = colour.tones.solid
        backTop = base.mixed(with: (0.10, 0.10, 0.12), share: 0.42)
        backBottom = base.mixed(with: (0.06, 0.06, 0.07), share: 0.58)
        // Slightly see through at the top, like frosted glass over the sheets.
        frontTop = base.mixed(with: (1, 1, 1), share: 0.38).opacity(0.92)
        frontBottom = base.mixed(with: (0.08, 0.08, 0.10), share: 0.12)
    }
}

extension Color {
    /// This colour with `share` of an sRGB colour mixed in, resolved for each appearance.
    func mixed(with other: (CGFloat, CGFloat, CGFloat), share: CGFloat) -> Color {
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
