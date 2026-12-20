import CoreGraphics
import MurmeliKit
import Testing

@Suite("The pill's places (#263, D-136)")
struct PillPlaceTests {
    let screen = CGRect(x: 0, y: 70, width: 1_440, height: 805)
    let panel = CGSize(width: 640, height: 180)

    @Test("The nearest edge centre wins")
    func nearest() {
        #expect(PillPlace.nearest(to: CGPoint(x: 720, y: 90), in: screen) == .bottom)
        #expect(PillPlace.nearest(to: CGPoint(x: 700, y: 860), in: screen) == .top)
        #expect(PillPlace.nearest(to: CGPoint(x: 30, y: 470), in: screen) == .left)
        #expect(PillPlace.nearest(to: CGPoint(x: 1_420, y: 500), in: screen) == .right)
        // Near the bottom left corner, a little closer to the bottom centre than to the left centre.
        #expect(PillPlace.nearest(to: CGPoint(x: 400, y: 75), in: screen) == .bottom)
        // Outside the screen, the nearest centre still.
        #expect(PillPlace.nearest(to: CGPoint(x: 2_000, y: 470), in: screen) == .right)
    }

    @Test("Each place puts the panel 8 pt inside its edge, centred along it, inside the visible area")
    func origins() {
        for place in PillPlace.allCases {
            let frame = CGRect(origin: place.panelOrigin(panel: panel, in: screen), size: panel)
            #expect(screen.contains(frame), "\(place) \(frame)")
            switch place {
            case .bottom:
                #expect(frame.minY == screen.minY + 8)
                #expect(frame.midX == screen.midX)
            case .top:
                #expect(frame.maxY == screen.maxY - 8)
                #expect(frame.midX == screen.midX)
            case .left:
                #expect(frame.minX == screen.minX + 8)
                #expect(frame.midY == screen.midY)
            case .right:
                #expect(frame.maxX == screen.maxX - 8)
                #expect(frame.midY == screen.midY)
            }
        }
    }

    @Test("A display left of and below the main one, and a Dock at the side")
    func otherDisplays() {
        let left = CGRect(x: -1_920, y: -300, width: 1_920, height: 1_055)
        #expect(PillPlace.nearest(to: CGPoint(x: -1_900, y: 200), in: left) == .left)
        let frame = CGRect(origin: PillPlace.right.panelOrigin(panel: panel, in: left), size: panel)
        #expect(frame.maxX == -8)
        #expect(left.contains(frame))
        // The Dock on the left leaves the visible area narrower: the left place stays beside it.
        let docked = CGRect(x: 80, y: 0, width: 1_360, height: 875)
        #expect(PillPlace.left.panelOrigin(panel: panel, in: docked).x == 88)
    }

    @Test("A stored value: unknown or missing reads as the bottom, today's place")
    func stored() {
        #expect(PillPlace(stored: nil) == .bottom)
        #expect(PillPlace(stored: "corner") == .bottom)
        #expect(PillPlace(stored: "top") == .top)
        #expect(PillPlace.allCases.map(\.rawValue) == ["bottom", "top", "left", "right"])
    }
}
