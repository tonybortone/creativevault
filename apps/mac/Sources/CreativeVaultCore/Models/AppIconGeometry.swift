import CoreGraphics

/// The app icon's proportions as fractions of the tile (tile = 1), and its hairline opacities.
/// Source of truth: packages/tokens/assets/icon/geometry.json, written by its source/final.py.
/// Each constant has the name of its key in that file; AppIconGeometryTests keeps them equal.
public enum AppIconGeometry {
    public static let tileCornerRadius: CGFloat = 0.225
    public static let card = CGRect(x: 0.216, y: 0.1553, width: 0.5097, height: 0.6262)
    public static let cardCornerRadius: CGFloat = 0.1335
    public static let stroke: CGFloat = 0.0728
    public static let backOffset = CGSize(width: 0.0583, height: 0.0631)
    public static let ribbonCentreX: CGFloat = 0.532
    public static let ribbonWidth: CGFloat = 0.1311
    public static let ribbonLength: CGFloat = 0.3034
    public static let ribbonNotch: CGFloat = 0.0631
    public static let ribbonCornerRadius: CGFloat = 0.0146
    public static let ribbonNotchRadius: CGFloat = 0.0087
    public static let edgeOpacityLight: Double = 0.1
    public static let edgeOpacityDark: Double = 0.18
}
