import CoreGraphics

/// The marmot drawn in code (D-69): one flat figure, the reference SVGs in `docs/design/` give the geometry.
public enum Marmot {

    /// The menu bar marmot's square, in the SVG's units (`docs/design/marmot-menubar.svg`): head and shoulders (#183).
    public static let menuBarViewBox = CGRect(x: 36, y: 22, width: 124, height: 124)

    /// The menu bar marmot (#183, D-94, chosen by the owner over D-73's profile with whistle bars): the filled figure's
    /// head and shoulders inside a circle around the head, so the bottom is round instead of cut off; no bars. One
    /// color; the eye is `menuBarEye`, cut out of it on Retina displays only.
    public static func menuBarFigure() -> CGPath {
        figure().intersection(CGPath(ellipseIn: menuBarViewBox, transform: nil))
    }

    /// The side profile every marmot shares (`docs/design/*.svg`), closed along the bottom at y 234.
    public static func profile(closed: Bool = true) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 58, y: closed ? 234 : 222))
        if closed {
            path.addCurve(to: CGPoint(x: 52, y: 118), control1: CGPoint(x: 44, y: 200), control2: CGPoint(x: 42, y: 150))
        } else {
            path.addCurve(to: CGPoint(x: 52, y: 118), control1: CGPoint(x: 44, y: 194), control2: CGPoint(x: 42, y: 150))
        }
        let curves: [(CGPoint, CGPoint, CGPoint)] = [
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
        ]
        for (c1, c2, end) in rest { path.addCurve(to: end, control1: c1, control2: c2) }
        if closed {
            path.addCurve(to: CGPoint(x: 152, y: 234), control1: CGPoint(x: 150, y: 224), control2: CGPoint(x: 154, y: 228))
            path.closeSubpath()
        }
        return path
    }

    static func circle(x: CGFloat, y: CGFloat, radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
    }

    // MARK: - The filled figure (`docs/design/marmot.svg`): setup assistant (#130)

    /// The figure's square, in the SVG's units.
    public static let figureViewBox = CGRect(x: 0, y: 0, width: 220, height: 240)

    /// Profile and ear, one flat color.
    public static func figure() -> CGPath {
        let path = CGMutablePath()
        path.addPath(profile())
        path.addEllipse(in: circle(x: 86, y: 42, radius: 9))
        return path
    }

    /// The three whistle bars; each carries the whole gradient across its own box, as in the SVG.
    public static let figureWhistleBars = [
        CGRect(x: 156, y: 57, width: 8, height: 18), CGRect(x: 170, y: 49, width: 8, height: 34),
        CGRect(x: 184, y: 55, width: 8, height: 22),
    ]

    /// The three whistle bars as one path.
    public static func figureWhistle() -> CGPath {
        let path = CGMutablePath()
        for bar in figureWhistleBars { path.addRoundedRect(in: bar, cornerWidth: 4, cornerHeight: 4) }
        return path
    }

    /// The eye, cut out of the figure.
    public static let figureEye = circle(x: 120, y: 52, radius: 3.5)

    // MARK: - The line mark (`docs/design/marmot-line.svg`): empty history (#130)

    /// The line mark's square, in the SVG's units.
    public static let lineViewBox = CGRect(x: 20, y: 20, width: 190, height: 210)

    /// Stroked at width 7 with round caps and joins: the open profile, the ground, the ear's arc and three bars.
    public static func lineMark() -> CGPath {
        let path = CGMutablePath()
        path.addPath(profile(closed: false))
        path.move(to: CGPoint(x: 30, y: 222))
        path.addLine(to: CGPoint(x: 170, y: 222))
        // The ear: the arc from (79, 47) the long way round to (92, 36), radius 9.
        let center = CGPoint(x: 83.6, y: 39.3)
        let start = atan2(47 - center.y, 79 - center.x)
        let end = atan2(36 - center.y, 92 - center.x)
        path.move(to: CGPoint(x: 79, y: 47))
        path.addArc(center: center, radius: 9, startAngle: start, endAngle: end, clockwise: false)
        for (x, top, bottom) in [(160.0, 60.0, 72.0), (174.0, 52.0, 80.0), (188.0, 58.0, 74.0)] {
            path.move(to: CGPoint(x: x, y: top))
            path.addLine(to: CGPoint(x: x, y: bottom))
        }
        return path
    }

    /// The line mark's eye, filled.
    public static let lineEye = circle(x: 120, y: 53, radius: 5)

    /// The eye, cut out of the figure on Retina displays; below that it would be a blurred pixel (`docs/design.md` 8.2).
    public static let menuBarEye = circle(x: 120, y: 52, radius: 7)
}
