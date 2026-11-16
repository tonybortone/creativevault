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

    private var icon: AppIcon {
        switch style {
        case .warning: .warning
        case .info: .info
        case .error: .xCircle
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AppIconImage(icon, size: 20)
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
                IconButton(icon: .x, label: "Close", size: 24, bordered: false, tint: Theme.textTertiary, action: onClose)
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
    let icon: AppIcon
    var tones: AccentTones = .blue
    var size: CGFloat = 50

    var body: some View {
        AppIconImage(icon, size: size * 0.45)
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

/// The CreativeVault app icon, "Kept card": a save with a second save behind it and a
/// bookmark in its top edge. Same drawing as apps/mac/Icon/AppIcon.icon, from the tile
/// fractions in AppIconGeometry. Light: white tile, black glyph. Dark: black tile, white glyph.
/// The hairline is the artwork's (black 10 percent, white 18 percent). The shadow is the app's
/// float shadow: the artwork's drop shadow belongs to the Dock image, not to a page.
struct AppIconView: View {
    var size: CGFloat = 80
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let g = AppIconGeometry.self
        let tile = RoundedRectangle(cornerRadius: size * g.tileCornerRadius, style: .continuous)
        let edge = scheme == .dark ? g.edgeOpacityDark : g.edgeOpacityLight
        ZStack(alignment: .topLeading) {
            tile.fill(Theme.textOnInverse)
            KeptCardGlyph(size: size, ink: Theme.surfaceInverse, paper: Theme.textOnInverse)
            tile.strokeBorder(Theme.surfaceInverse.opacity(edge), lineWidth: 1)
        }
        .frame(width: size, height: size)
        .floatShadow()
        .accessibilityHidden(true)
    }
}

/// The icon's glyph: the back card; the front card, paper only up to the stroke's centre line
/// (so its edge never shows as a light seam against the back card) under its stroke; the ribbon.
struct KeptCardGlyph: View {
    let size: CGFloat
    let ink: Color
    let paper: Color

    var body: some View {
        let g = AppIconGeometry.self
        let card = RoundedRectangle(cornerRadius: size * g.cardCornerRadius, style: .continuous)
        let x = size * g.card.minX, y = size * g.card.minY
        let w = size * g.card.width, h = size * g.card.height
        ZStack(alignment: .topLeading) {
            card.fill(ink).frame(width: w, height: h)
                .offset(x: x + size * g.backOffset.width, y: y + size * g.backOffset.height)
            card.inset(by: size * g.stroke / 2).fill(paper).frame(width: w, height: h).offset(x: x, y: y)
            card.strokeBorder(ink, lineWidth: size * g.stroke).frame(width: w, height: h).offset(x: x, y: y)
            RibbonShape(notch: g.ribbonNotch / g.ribbonLength,
                        cornerRadius: size * g.ribbonCornerRadius,
                        notchRadius: size * g.ribbonNotchRadius)
                .fill(ink)
                .frame(width: size * g.ribbonWidth, height: size * g.ribbonLength)
                .offset(x: size * (g.ribbonCentreX - g.ribbonWidth / 2), y: y)
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }
}

/// A bookmark ribbon: a rectangle with a V notch cut into its foot. `notch` is a share of its
/// height. The two foot corners are rounded by `cornerRadius` and the notch by `notchRadius`
/// (points), like the artwork; the top corners stay square under the card's stroke.
struct RibbonShape: Shape {
    var notch: CGFloat
    var cornerRadius: CGFloat = 0
    var notchRadius: CGFloat = 0

    func path(in r: CGRect) -> Path {
        let tip = CGPoint(x: r.midX, y: r.maxY - r.height * notch)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: tip, radius: cornerRadius)
        p.addArc(tangent1End: tip, tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: notchRadius)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: cornerRadius)
        p.closeSubpath()
        return p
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
