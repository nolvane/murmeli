import CoreGraphics
import Testing
@testable import MurmeliKit

@Suite("Menu bar icon per state (#40, #156)", .timeLimit(.minutes(1)))
struct StatusIconTests {

    @Test("Ready: the plain marmot, no badge")
    func ready() {
        #expect(StatusIcon.look(for: .ready) == StatusIcon.Look(badge: nil, tintRed: false))
    }

    @Test("Every other state keeps the marmot and adds its own badge (AC5, AC7)")
    func badges() {
        #expect(StatusIcon.look(for: .downloading).badge == .download)
        #expect(StatusIcon.look(for: .preparing).badge == .preparing)
        #expect(StatusIcon.look(for: .transcribing).badge == .transcribing)
        #expect(StatusIcon.look(for: .failed).badge == .failed)
        let symbols = StatusIcon.Badge.allCases.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
        #expect(symbols.allSatisfy { $0.hasSuffix(".fill") })
    }

    @Test("Recording keeps the marmot and adds a red dot in the badge corner (owner's decision, 2026-12-09)")
    func recording() {
        #expect(StatusIcon.look(for: .recording) == StatusIcon.Look(badge: .recording, tintRed: true))
        #expect(StatusIcon.Badge.recording.symbol == "circle.fill")
        // Only recording is red: the other states stay template images the menu bar tints.
        for phase in [StatusIcon.Phase.downloading, .preparing, .ready, .transcribing, .failed] {
            #expect(!StatusIcon.look(for: phase).tintRed)
        }
    }

    @Test("The badges are filled SF Symbols: download arrow and three dots (owner's decision)")
    func badgeSymbols() {
        #expect(StatusIcon.Badge.download.symbol == "arrow.down.circle.fill")
        #expect(StatusIcon.Badge.preparing.symbol == "ellipsis.circle.fill")
    }

    @Test("The menu bar marmot: head and shoulders inside its square, rounded at the bottom, no bars (#183)")
    func marmot() {
        let figure = Marmot.menuBarFigure()
        let box = Marmot.menuBarViewBox
        #expect(box.insetBy(dx: -0.5, dy: -0.5).contains(figure.boundingBox))
        // The eye sits in the head; the ear is part of the shape.
        #expect(box.contains(Marmot.menuBarEye))
        #expect(figure.contains(CGPoint(x: Marmot.menuBarEye.midX, y: Marmot.menuBarEye.midY)))
        #expect(figure.contains(CGPoint(x: 86, y: 40)))
        // Round at the bottom: the square's bottom corners stay empty, and nothing stands where the bars were.
        #expect(!figure.contains(CGPoint(x: box.minX + 6, y: box.maxY - 6)))
        #expect(!figure.contains(CGPoint(x: box.maxX - 6, y: box.maxY - 6)))
        // In front of the chest, inside the circle, stays empty: no bars and nothing else there.
        #expect(!figure.contains(CGPoint(x: 145, y: 100)))
    }

    @Test("The filled figure and the line mark share the profile; the eyes sit in the head (#130)")
    func figures() {
        // The ear overlaps the head; filled with the nonzero rule it must not punch a hole where they meet.
        let overlap = CGPoint(x: 88, y: 44)
        #expect(Marmot.figure().contains(overlap))
        #expect(Marmot.menuBarFigure().contains(overlap))
        let figure = Marmot.figure()
        #expect(figure.contains(CGPoint(x: Marmot.figureEye.midX, y: Marmot.figureEye.midY)))
        #expect(Marmot.figureViewBox.contains(Marmot.figureWhistle().boundingBox))
        // Three bars, apart from the head.
        #expect(Marmot.figureWhistle().boundingBox.minX > 150)
        #expect(Marmot.profile().contains(CGPoint(x: Marmot.lineEye.midX, y: Marmot.lineEye.midY)))
        // The line mark stays inside its square, stroke included (width 7).
        #expect(Marmot.lineViewBox.insetBy(dx: -3.5, dy: -3.5).contains(Marmot.lineMark().boundingBoxOfPath))
    }

    @Test("At 16 pt the eye stays clear of the badge and its gap, in the canvas of a 22 and a 24 pt menu bar (#183)")
    func marmotAtMenuBarSize() {
        let size = CGSize(width: 16, height: 16)
        let box = Marmot.menuBarViewBox
        let scale = size.width / box.width
        let eye = CGRect(x: (Marmot.menuBarEye.minX - box.minX) * scale,
                         y: size.height - (Marmot.menuBarEye.maxY - box.minY) * scale,
                         width: Marmot.menuBarEye.width * scale, height: Marmot.menuBarEye.height * scale)
        for thickness in [22.0, 24.0] {
            let canvas = StatusIconLayout.canvasSize(symbol: size, thickness: thickness)
            let origin = StatusIconLayout.drawRect(symbol: size, canvas: canvas, scale: 2).origin
            let cut = StatusIconLayout.badgeRect(canvas: canvas, scale: 2)
                .insetBy(dx: -StatusIconLayout.badgeGap, dy: -StatusIconLayout.badgeGap)
            #expect(!cut.intersects(eye.offsetBy(dx: origin.x, dy: origin.y)))
        }
    }
}
