import CreativeVaultCore
import SwiftUI

/// Inline notice: warning (orange), info (blue) or error (red).
struct Banner: View {
    enum Style { case warning, info, error }

    let style: Style
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var onClose: (() -> Void)? = nil

    private var tones: AccentTones {
        switch style {
        case .warning: .orange
        case .info: .blue
        case .error: .red
        }
    }

    private var symbol: String {
        switch style {
        case .warning: "exclamationmark.triangle"
        case .info: "info.circle"
        case .error: "xmark.circle"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tones.text)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).textStyle(.label).foregroundStyle(Theme.textPrimary)
                Text(message).textStyle(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 12)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(LinkButtonStyle(color: tones.text))
            }
            if let onClose {
                IconButton(symbol: "xmark", label: "Close", size: 24, bordered: false, tint: Theme.textTertiary, action: onClose)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(tones.tint, in: RoundedRectangle(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(tones.soft))
        .accessibilityElement(children: .contain)
    }
}

/// Grouped card of settings rows with hairline dividers.
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .padding(.horizontal, 16)
        .background(Theme.surfaceCard, in: RoundedRectangle(cornerRadius: Radius.panel))
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var titleColor: Color = Theme.textPrimary
    var showsDivider = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).textStyle(.labelRegular).foregroundStyle(titleColor)
                    if let subtitle {
                        Text(subtitle).textStyle(.caption).fontWeight(.regular).foregroundStyle(Theme.textTertiary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 12)
                trailing
            }
            .padding(.vertical, 12)
            if showsDivider {
                Rectangle().fill(Theme.lineHairline).frame(height: 1)
            }
        }
    }
}

/// Section label above a settings card or a group of folders.
struct SectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .textStyle(.label)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A white dialog card centred over a dim layer.
struct DialogCard<Content: View>: View {
    var width: CGFloat = 380
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(24)
        .frame(width: width, alignment: .leading)
        .background(Theme.surfacePage, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Theme.lineHairline))
        .dialogShadow()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// Round tinted icon at the top of a dialog or empty state.
struct DialogIcon: View {
    let symbol: String
    var tones: AccentTones = .blue
    var size: CGFloat = 50

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.36, weight: .medium))
            .foregroundStyle(tones.solid)
            .frame(width: size, height: size)
            .background(tones.tint, in: Circle())
            .accessibilityHidden(true)
    }
}

/// The back of a folder: the body with a tab on the top left and a soft S shoulder.
struct FolderBackShape: Shape {
    /// Tab width, as a share of the width.
    var tab: CGFloat = 0.40
    /// Tab height, as a share of the height.
    var lip: CGFloat = 0.16
    var radius: CGFloat

    func path(in r: CGRect) -> Path {
        let tw = r.width * tab, th = r.height * lip, s = th * 0.9
        let corner = min(radius, r.height / 2, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + corner))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + tw, y: r.minY), radius: corner * 0.8)
        p.addLine(to: CGPoint(x: r.minX + tw - s, y: r.minY))
        p.addCurve(to: CGPoint(x: r.minX + tw + s, y: r.minY + th),
                   control1: CGPoint(x: r.minX + tw, y: r.minY),
                   control2: CGPoint(x: r.minX + tw, y: r.minY + th))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY + th), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: corner)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: corner)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: corner)
        p.closeSubpath()
        return p
    }
}

/// A space or folder, drawn as one shape in two layers in the space's own tones: a back
/// plate with a tab (soft) and a front flap (solid, with a faint inner edge so yellow and
/// teal keep an outline on white). Open, the flap tips toward you; as a drop target it tips
/// further and the folder grows. Reduced motion: no tilt or growth, a shorter flap when open.
struct FolderGlyph: View {
    let colour: SpaceColour
    var size: CGFloat = 16
    var isOpen = false
    var isTargeted = false
    @Environment(\.cvReduceMotion) private var reduceMotion

    var body: some View {
        let tones = colour.tones
        let height = size * 0.82, radius = size * 0.19
        let flap = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack(alignment: .bottom) {
            FolderBackShape(radius: radius).fill(tones.soft)
            flap.fill(tones.solid)
                .overlay(flap.strokeBorder(tones.text.opacity(0.3), lineWidth: 0.5))
                .frame(height: height * (reduceMotion && isOpen ? 0.6 : 0.74))
                .rotation3DEffect(.degrees(-tilt), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.6)
        }
        .frame(width: size, height: height)
        .frame(width: size, height: size)
        .scaleEffect(isTargeted && !reduceMotion ? 1.15 : 1)
        .animation(Motion.animation(reduceMotion), value: isOpen)
        .animation(Motion.animation(reduceMotion), value: isTargeted)
        .accessibilityHidden(true)
    }

    private var tilt: Double { reduceMotion ? 0 : (isTargeted ? 34 : isOpen ? 22 : 0) }
}

/// The CreativeVault app icon, drawn in code: stacked cards on a gradient tile.
/// `mono` is the black and white version used in the setup flow.
struct AppIconView: View {
    var size: CGFloat = 80
    var mono = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .fill(mono ? AnyShapeStyle(Theme.surfaceInverse) : AnyShapeStyle(LinearGradient(colors: [Theme.accentBlueSolid, Theme.accentIndigoSolid], startPoint: .topLeading, endPoint: .bottomTrailing)))
            if mono {
                RoundedRectangle(cornerRadius: size * 0.09, style: .continuous)
                    .fill(Theme.textOnInverse)
                    .frame(width: size * 0.42, height: size * 0.52)
            } else {
                RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                    .fill(Theme.textOnInverse.opacity(0.55))
                    .frame(width: size * 0.44, height: size * 0.56)
                    .rotationEffect(.degrees(-8))
                    .offset(x: -size * 0.04, y: size * 0.01)
                RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
                    .fill(Theme.markWhite)
                    .frame(width: size * 0.42, height: size * 0.54)
                    .offset(x: size * 0.02)
                    .shadow(color: Shadows.floatColor, radius: 3, y: 2)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: mono ? .clear : Shadows.floatColor, radius: 10, y: 6)
        .accessibilityHidden(true)
    }
}

/// Initials in a round gradient, for the profile row.
struct Avatar: View {
    let name: String
    var size: CGFloat = 44

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(Theme.markWhite)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [Theme.accentOrangeSolid, Theme.accentPinkSolid], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
            .accessibilityHidden(true)
    }
}
