import MurmeliKit
import SwiftUI

/// The marmot of D-69, drawn in code from `docs/design/` (#130): decorative, so VoiceOver skips it.
enum MarmotColors {
    /// `docs/design.md` 8.3: the figure and the whistle's three stops, light and dark.
    static func figure(dark: Bool) -> Color { dark ? Color(hex: 0xD9D4FF) : Color(hex: 0x2E2A5C) }
    static func whistle(dark: Bool) -> [Color] {
        dark ? [Color(hex: 0x4DC7FF), Color(hex: 0x786BFF), Color(hex: 0xFF5C9E)]
            : [Color(hex: 0x2BA6DE), Color(hex: 0x6253E6), Color(hex: 0xE2478F)]
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// The filled figure with its whistle in the gradient, the eye cut out (setup assistant, `docs/design.md` 8.4).
struct MarmotFigure: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let box = Marmot.figureViewBox
            let scale = min(size.width / box.width, size.height / box.height)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            let dark = colorScheme == .dark
            context.drawLayer { layer in
                layer.fill(Path(Marmot.figure()), with: .color(MarmotColors.figure(dark: dark)))
                // Each bar runs the gradient corner to corner on its own (the SVG's objectBoundingBox).
                for bar in Marmot.figureWhistleBars {
                    layer.fill(Path(roundedRect: bar, cornerRadius: bar.width / 2),
                               with: .linearGradient(Gradient(colors: MarmotColors.whistle(dark: dark)),
                                                     startPoint: CGPoint(x: bar.minX, y: bar.minY),
                                                     endPoint: CGPoint(x: bar.maxX, y: bar.maxY)))
                }
                layer.blendMode = .clear
                layer.fill(Path(ellipseIn: Marmot.figureEye), with: .color(.black))
            }
        }
        .aspectRatio(Marmot.figureViewBox.width / Marmot.figureViewBox.height, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The line mark in one color, the size of a `ContentUnavailableView` symbol (empty history, `docs/design.md` 8.4).
struct MarmotLineMark: View {
    var body: some View {
        Canvas { context, size in
            let box = Marmot.lineViewBox
            let scale = min(size.width / box.width, size.height / box.height)
            context.translateBy(x: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            let color = GraphicsContext.Shading.color(Color(nsColor: .secondaryLabelColor))
            context.stroke(Path(Marmot.lineMark()), with: color,
                           style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: Marmot.lineEye), with: color)
        }
        .accessibilityHidden(true)
    }
}
