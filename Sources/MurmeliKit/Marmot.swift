import CoreGraphics

/// The marmot drawn in code (D-69): one flat figure, the reference SVGs in `docs/design/` give the geometry.
public enum Marmot {

    /// The square the menu bar marmot is cut from, in the SVG's units (`docs/design/marmot-menubar.svg`): the body
    /// runs off its bottom edge.
    public static let menuBarViewBox = CGRect(x: 44, y: 30, width: 150, height: 150)

    /// The menu bar marmot (#156, D-73): the side profile with its ear and two whistle bars, in the SVG's units with
    /// y pointing down. One color; the eye is `menuBarEye`, cut out of it on Retina displays only.
    /// - Parameter oneX: for a display without Retina: the outer bar moves out (`menuBarWhistleOneX`), so a pixel
    ///   stays clear between the bars.
    public static func menuBarFigure(oneX: Bool = false) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 58, y: 234))
        let curves: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: 44, y: 200), CGPoint(x: 42, y: 150), CGPoint(x: 52, y: 118)),
            (CGPoint(x: 58, y: 98), CGPoint(x: 66, y: 88), CGPoint(x: 70, y: 78)),
            (CGPoint(x: 66, y: 58), CGPoint(x: 78, y: 40), CGPoint(x: 96, y: 36)),
            (CGPoint(x: 112, y: 32), CGPoint(x: 130, y: 40), CGPoint(x: 140, y: 54)),
        ]
        for (c1, c2, end) in curves { path.addCurve(to: end, control1: c1, control2: c2) }
        path.addLine(to: CGPoint(x: 148, y: 63))
        let rest: [(CGPoint, CGPoint, CGPoint)] = [
            (CGPoint(x: 150, y: 68), CGPoint(x: 146, y: 72), CGPoint(x: 140, y: 74)),
            (CGPoint(x: 132, y: 77), CGPoint(x: 126, y: 80), CGPoint(x: 124, y: 88)),
            (CGPoint(x: 123, y: 96), CGPoint(x: 128, y: 104), CGPoint(x: 134, y: 110)),
            (CGPoint(x: 142, y: 116), CGPoint(x: 142, y: 124), CGPoint(x: 136, y: 128)),
            (CGPoint(x: 142, y: 150), CGPoint(x: 148, y: 190), CGPoint(x: 142, y: 222)),
            (CGPoint(x: 150, y: 224), CGPoint(x: 154, y: 228), CGPoint(x: 152, y: 234)),
        ]
        for (c1, c2, end) in rest { path.addCurve(to: end, control1: c1, control2: c2) }
        path.closeSubpath()
        // The ear.
        path.addEllipse(in: CGRect(x: 86 - 12, y: 42 - 12, width: 24, height: 24))
        for bar in oneX ? menuBarWhistleOneX : menuBarWhistle {
            path.addRoundedRect(in: bar, cornerWidth: bar.width / 2, cornerHeight: bar.width / 2)
        }
        return path
    }

    /// The two whistle bars, in the SVG's units.
    public static let menuBarWhistle = [
        CGRect(x: 158, y: 56, width: 11, height: 22),
        CGRect(x: 176, y: 44, width: 11, height: 46),
    ]

    /// The bars on a display without Retina: the outer one 4.5 units further out, so at 14 pt they are about 1 pt
    /// (one pixel) apart instead of 0.65 pt.
    public static let menuBarWhistleOneX = [
        CGRect(x: 158, y: 56, width: 11, height: 22),
        CGRect(x: 180.5, y: 44, width: 11, height: 46),
    ]

    /// The eye, cut out of the figure on Retina displays; below that it would be a blurred pixel (`docs/design.md` 8.2).
    public static let menuBarEye = CGRect(x: 120 - 6, y: 54 - 6, width: 12, height: 12)

    /// A rectangle in the SVG's units as it lands in an image of `size` points drawn from `menuBarViewBox`, with
    /// y pointing up as in AppKit.
    public static func menuBarRect(_ rect: CGRect, inImageOf size: CGSize) -> CGRect {
        let box = menuBarViewBox
        let sx = size.width / box.width, sy = size.height / box.height
        return CGRect(x: (rect.minX - box.minX) * sx, y: size.height - (rect.maxY - box.minY) * sy,
                      width: rect.width * sx, height: rect.height * sy)
    }
}
