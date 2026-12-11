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

    @Test("The menu bar marmot: profile, ear and two whistle bars inside its square; the eye inside the head")
    func marmot() {
        let figure = Marmot.menuBarFigure()
        let box = Marmot.menuBarViewBox
        #expect(Marmot.menuBarWhistle.count == 2)
        for bar in Marmot.menuBarWhistle { #expect(box.contains(bar)) }
        #expect(box.contains(Marmot.menuBarEye))
        #expect(figure.contains(CGPoint(x: Marmot.menuBarEye.midX, y: Marmot.menuBarEye.midY)))
        // The two bars stand apart from each other and from the head.
        let bars = Marmot.menuBarWhistle
        #expect(bars[1].minX > bars[0].maxX)
        #expect(bars[0].minX > 150)
        // The body runs off the square's bottom edge.
        #expect(figure.boundingBox.maxY > box.maxY)
    }

    @Test("The filled figure and the line mark share the profile; the eyes sit in the head (#130)")
    func figures() {
        // The ear overlaps the head; filled with the nonzero rule it must not punch a hole where they meet.
        let overlap = CGPoint(x: 88, y: 44)
        #expect(Marmot.figure().contains(overlap))
        #expect(Marmot.menuBarFigure().contains(overlap))
        #expect(Marmot.menuBarFigure(oneX: true).contains(overlap))
        let figure = Marmot.figure()
        #expect(figure.contains(CGPoint(x: Marmot.figureEye.midX, y: Marmot.figureEye.midY)))
        #expect(Marmot.figureViewBox.contains(Marmot.figureWhistle().boundingBox))
        // Three bars, apart from the head.
        #expect(Marmot.figureWhistle().boundingBox.minX > 150)
        #expect(Marmot.profile().contains(CGPoint(x: Marmot.lineEye.midX, y: Marmot.lineEye.midY)))
        // The line mark stays inside its square, stroke included (width 7).
        #expect(Marmot.lineViewBox.insetBy(dx: -3.5, dy: -3.5).contains(Marmot.lineMark().boundingBoxOfPath))
    }

    @Test("At 14 pt the two bars stay apart, and the badge with its gap only trims their feet")
    func marmotAtMenuBarSize() {
        let size = CGSize(width: 14, height: 14)
        let bars = Marmot.menuBarWhistle.map { Marmot.menuBarRect($0, inImageOf: size) }
        #expect(bars[1].minX - bars[0].maxX >= 0.6)
        // Without Retina the bars stand a whole pixel apart and stay inside the square.
        let oneX = Marmot.menuBarWhistleOneX.map { Marmot.menuBarRect($0, inImageOf: size) }
        #expect(oneX[1].minX - oneX[0].maxX >= 1)
        #expect(oneX[1].maxX <= size.width)
        let canvas = CGSize(width: 14, height: 16)
        let origin = StatusIconLayout.drawRect(symbol: size, canvas: canvas, scale: 2).origin
        let cut = StatusIconLayout.badgeRect(canvas: canvas, scale: 2)
            .insetBy(dx: -StatusIconLayout.badgeGap, dy: -StatusIconLayout.badgeGap)
        for bar in (bars + oneX).map({ $0.offsetBy(dx: origin.x, dy: origin.y) }) {
            let trimmed = max(0, cut.maxY - bar.minY)
            #expect(trimmed < bar.height / 2)
        }
    }
}
