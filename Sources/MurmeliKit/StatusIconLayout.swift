import CoreGraphics

/// Where the menu bar symbol is drawn inside a fixed canvas (#20, D-22).
///
/// A bare SF Symbol image has no canvas of its own: the status item button lays its glyph out for the
/// display it was set on. A canvas of whole points, with the symbol centered on the pixel grid of the
/// context it is drawn in, gives AppKit an image it redraws for each display's scale.
public enum StatusIconLayout {
    /// Room above and below the symbol, in points.
    public static let verticalRoom: CGFloat = 1

    /// Whole points, as wide as the symbol and with `verticalRoom` above and below it, but never taller
    /// than the menu bar unless the symbol itself is (it is never shrunk, decision 2 on #20).
    public static func canvasSize(symbol: CGSize, thickness: CGFloat) -> CGSize {
        let height = max(symbol.height.rounded(.up), min(thickness, (symbol.height + 2 * verticalRoom).rounded(.up)))
        return CGSize(width: symbol.width.rounded(.up), height: height)
    }

    /// The symbol at its own size, centered in the canvas, its origin on the pixel grid of `scale`
    /// (device pixels per point; anything not positive counts as 1).
    public static func drawRect(symbol: CGSize, canvas: CGSize, scale: CGFloat) -> CGRect {
        let scale = scale > 0 && scale.isFinite ? scale : 1
        func snap(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let origin = CGPoint(x: snap((canvas.width - symbol.width) / 2), y: snap((canvas.height - symbol.height) / 2))
        return CGRect(origin: origin, size: symbol)
    }

    /// Diameter of the badge circle in the bottom trailing corner while the model is not ready (#40).
    public static let badgeDiameter: CGFloat = 8

    /// Clear space cut around the badge, so it reads apart from the waveform.
    public static let badgeGap: CGFloat = 1.5

    /// The badge circle in the bottom trailing corner of the canvas, inside it and on the pixel grid of
    /// `scale`. The canvas comes from the base symbol alone, so the badge never makes the icon bigger (D-22).
    public static func badgeRect(canvas: CGSize, scale: CGFloat) -> CGRect {
        let scale = scale > 0 && scale.isFinite ? scale : 1
        func snapDown(_ value: CGFloat) -> CGFloat { (value * scale).rounded(.down) / scale }
        let x = snapDown(max(0, canvas.width - badgeDiameter))
        return CGRect(x: x, y: 0, width: badgeDiameter, height: badgeDiameter)
    }
}
