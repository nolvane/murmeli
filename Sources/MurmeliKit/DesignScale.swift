import CoreGraphics

/// The app style's measures (#157, D-70, `docs/design.md` 4): one scale for spacing, two corner radii and the type
/// sizes of titles. The dictation pill keeps its own values (`OverlayPalette`, `docs/design.md` 3).
public enum DesignScale {
    /// Every spacing in the windows comes from these, in points.
    public static let spacings: [CGFloat] = [4, 8, 12, 16, 24, 36]
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 36

    /// A settings page: 36 pt above its title, 48 pt at its sides.
    public static let pageTop: CGFloat = 36
    public static let pageSide: CGFloat = 48

    /// Controls and rows.
    public static let controlRadius: CGFloat = 7
    /// Windows and grouped content.
    public static let groupRadius: CGFloat = 12

    /// A settings page's title, and the setup assistant's step title (bold).
    public static let pageTitle: CGFloat = 22
    public static let setupTitle: CGFloat = 30

    /// The settings sidebar's width.
    public static let sidebarWidth: CGFloat = 200

    /// Whether a value is on the spacing scale (0 counts: no space).
    public static func isOnScale(_ value: CGFloat) -> Bool {
        value == 0 || spacings.contains(value)
    }
}
