import CreativeVaultCore
import SwiftUI

/// One of the app's icons (`AppIcon`, Phosphor), drawn in the current foreground style at `size`
/// points. Every icon in the app's own views comes from here; menus keep macOS's own drawing.
struct AppIconImage: View {
    let icon: AppIcon
    var size: CGFloat

    init(_ icon: AppIcon, size: CGFloat = 16) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        AppIconShape(icon: icon)
            .fill(.foreground)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// An icon's path, scaled from Phosphor's 256 grid into the middle of its frame.
struct AppIconShape: Shape {
    let icon: AppIcon

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / AppIcon.gridSize
        let x = rect.midX - AppIcon.gridSize * scale / 2
        let y = rect.midY - AppIcon.gridSize * scale / 2
        let transform = CGAffineTransform(translationX: x, y: y).scaledBy(x: scale, y: scale)
        return Path(icon.cgPath).applying(transform)
    }
}

/// A label with one of the app's icons, for buttons in the app's own views. Menus use
/// `Label(_:systemImage:)` and stay as macOS draws them.
struct AppLabel: View {
    let title: String
    let icon: AppIcon
    var iconSize: CGFloat = 14

    init(_ title: String, icon: AppIcon, iconSize: CGFloat = 14) {
        self.title = title
        self.icon = icon
        self.iconSize = iconSize
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            AppIconImage(icon, size: iconSize)
        }
    }
}
