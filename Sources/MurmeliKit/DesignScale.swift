import CoreGraphics

/// The app style's measures (#157, D-70; #213, D-108, `docs/design.md` 4): one scale for spacing, the corner radii, the
/// controls' height and the type sizes. The dictation pill keeps its own values (`OverlayPalette`, `docs/design.md` 3).
public enum DesignScale {
    /// Every spacing in the windows comes from these, in points.
    public static let spacings: [CGFloat] = [4, 8, 12, 16, 24, 32]
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32

    /// A settings page's column (#215, D-111): at most 680 pt wide, in the page's middle, with at least 40 pt at its sides.
    public static let column: CGFloat = 680
    public static let columnSide: CGFloat = 40

    /// The main window (#214, D-109): the page's header starts 28 pt from the top edge, with 32 pt at the page's sides; the
    /// sidebar is 216 pt wide, its first 52 pt hold the window's buttons, its rows are 32 pt high.
    public static let headerTop: CGFloat = 28
    public static let pageMargin: CGFloat = 32
    public static let sidebarWidth: CGFloat = 216
    public static let sidebarTop: CGFloat = 52
    public static let sidebarRow: CGFloat = 32
    /// The list beside a note (D-110).
    public static let notesList: CGFloat = 260

    /// Controls and rows.
    public static let controlRadius: CGFloat = 8
    /// What sits inside a control: a segment, a key cap.
    public static let innerRadius: CGFloat = 6
    /// Windows and grouped content.
    public static let groupRadius: CGFloat = 12

    /// Buttons, pop-up menus, fields, segments and shortcut fields, all equally high.
    public static let controlHeight: CGFloat = 30

    /// The type sizes: a page's title, a section's heading, a setting's name and all text, its help, table headers and
    /// key caps, a statistics figure, and the setup assistant's step title (bold).
    public static let pageTitle: CGFloat = 24
    public static let section: CGFloat = 16
    public static let body: CGFloat = 14
    public static let help: CGFloat = 13
    public static let caption: CGFloat = 12
    public static let figure: CGFloat = 26
    public static let setupTitle: CGFloat = 30
    /// The app's name in Settings → About.
    public static let appName: CGFloat = 20

    /// Whether a value is on the spacing scale (0 counts: no space).
    public static func isOnScale(_ value: CGFloat) -> Bool {
        value == 0 || spacings.contains(value)
    }
}
