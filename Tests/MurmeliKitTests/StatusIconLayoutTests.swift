import CoreGraphics
import Testing
@testable import MurmeliKit

@Suite("Menu bar icon canvas (#20)", .timeLimit(.minutes(1)))
struct StatusIconLayoutTests {

    /// Sizes of the status symbols at 13 pt, measured on macOS 26: 16 × 16 for waveform,
    /// waveform.circle, waveform.circle.fill and arrow.down.circle, 17 × 15 for exclamationmark.triangle;
    /// plus fractional ones as SF Symbols may report them on other systems.
    static let symbols: [CGSize] = [
        CGSize(width: 16, height: 16), CGSize(width: 17, height: 15),
        CGSize(width: 15.6, height: 14.2), CGSize(width: 16.4, height: 15.5),
    ]
    static let scales: [CGFloat] = [1, 1.5, 2, 2.25]
    /// `NSStatusBar.system.thickness`, which is also the width of a square status item.
    static let thickness: CGFloat = 22

    @Test("The canvas holds the whole symbol with room above and below", arguments: symbols)
    func canvasHoldsSymbol(symbol: CGSize) {
        let canvas = StatusIconLayout.canvasSize(symbol: symbol, thickness: Self.thickness)
        #expect(canvas.width >= symbol.width)
        #expect(canvas.height >= symbol.height + 2 * StatusIconLayout.verticalRoom)
        #expect(canvas.width == canvas.width.rounded(.up))
        #expect(canvas.height == canvas.height.rounded(.up))
    }

    @Test("The canvas is never taller than the menu bar and never wider than the square button",
          arguments: symbols)
    func canvasFitsBar(symbol: CGSize) {
        let canvas = StatusIconLayout.canvasSize(symbol: symbol, thickness: Self.thickness)
        #expect(canvas.height <= Self.thickness)
        #expect(canvas.width <= Self.thickness)
    }

    @Test("A symbol taller than the bar is not shrunk (decision 2)")
    func tallSymbolKeepsSize() {
        let canvas = StatusIconLayout.canvasSize(symbol: CGSize(width: 16, height: 21.5), thickness: Self.thickness)
        #expect(canvas.height >= 21.5)
    }

    @Test("The symbol is drawn at its own size, inside the canvas, centered and on the pixel grid",
          arguments: symbols, scales)
    func drawRectOnPixelGrid(symbol: CGSize, scale: CGFloat) {
        let canvas = StatusIconLayout.canvasSize(symbol: symbol, thickness: Self.thickness)
        let rect = StatusIconLayout.drawRect(symbol: symbol, canvas: canvas, scale: scale)
        #expect(rect.size == symbol)
        #expect(rect.minX >= 0 && rect.minY >= 0)
        #expect(rect.maxX <= canvas.width + 0.0001 && rect.maxY <= canvas.height + 0.0001)
        let x = rect.minX * scale, y = rect.minY * scale
        #expect(abs(x - x.rounded()) < 0.0001)
        #expect(abs(y - y.rounded()) < 0.0001)
        #expect(abs(rect.midY - canvas.height / 2) <= 0.5 / scale + 0.0001)
        #expect(abs(rect.midX - canvas.width / 2) <= 0.5 / scale + 0.0001)
    }

    @Test("An unknown or broken scale falls back to whole points")
    func badScale() {
        let rect = StatusIconLayout.drawRect(symbol: CGSize(width: 15.6, height: 14.2),
                                             canvas: CGSize(width: 16, height: 17), scale: 0)
        #expect(rect.minY == rect.minY.rounded())
    }
}
