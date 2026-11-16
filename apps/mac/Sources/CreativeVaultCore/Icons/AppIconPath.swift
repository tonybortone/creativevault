import CoreGraphics

extension AppIcon {
    /// The icon in Phosphor's 256 by 256 grid, parsed once by `SVGPath`.
    public var cgPath: CGPath { SVGPath.path(pathData) }

    /// The side of the grid the path data is drawn in.
    public static let gridSize: CGFloat = 256
}
