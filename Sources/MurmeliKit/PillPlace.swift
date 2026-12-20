import CoreGraphics

/// Where the pill shows on a display (#263, D-136): the centre of one of the four edges of the display's visible area,
/// chosen by dragging the pill there or in Settings → General. The bottom is the default and the place from before.
public enum PillPlace: String, CaseIterable, Sendable {
    case bottom, top, left, right

    /// The pill's panel this far inside the visible area's edge.
    public static let inset: CGFloat = 8

    /// A stored value; an unknown or missing one reads as the bottom.
    public init(stored: String?) {
        self = stored.flatMap(PillPlace.init(rawValue:)) ?? .bottom
    }

    /// The place whose edge centre is nearest to a point, also one outside the area.
    public static func nearest(to point: CGPoint, in area: CGRect) -> PillPlace {
        allCases.min { lhs, rhs in
            lhs.anchor(in: area).distance(to: point) < rhs.anchor(in: area).distance(to: point)
        } ?? .bottom
    }

    /// The edge centre of this place.
    public func anchor(in area: CGRect) -> CGPoint {
        switch self {
        case .bottom: CGPoint(x: area.midX, y: area.minY)
        case .top: CGPoint(x: area.midX, y: area.maxY)
        case .left: CGPoint(x: area.minX, y: area.midY)
        case .right: CGPoint(x: area.maxX, y: area.midY)
        }
    }

    /// The panel's origin (bottom left, screen coordinates) for this place: `inset` inside its edge, centred along it.
    public func panelOrigin(panel: CGSize, in area: CGRect) -> CGPoint {
        switch self {
        case .bottom: CGPoint(x: area.midX - panel.width / 2, y: area.minY + Self.inset)
        case .top: CGPoint(x: area.midX - panel.width / 2, y: area.maxY - Self.inset - panel.height)
        case .left: CGPoint(x: area.minX + Self.inset, y: area.midY - panel.height / 2)
        case .right: CGPoint(x: area.maxX - Self.inset - panel.width, y: area.midY - panel.height / 2)
        }
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
    }
}
