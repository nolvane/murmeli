// Draws the app icon at 1024×1024 into the PNG path given as the first argument.
// Run through scripts/make-icon.sh, which also builds the .icns.
import AppKit
import CoreGraphics

let size: CGFloat = 1024
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { fatalError("no context") }

// Squircle-ish tile with the standard macOS icon margins.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
context.addPath(tilePath)
context.setFillColor(color(0x0E1022))
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(tilePath)
context.clip()

// Deep night background.
let background = CGGradient(
    colorsSpace: space, colors: [color(0x23264A), color(0x0C0E1E)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(
    background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Soft aurora glow behind the waveform.
let glow = CGGradient(
    colorsSpace: space,
    colors: [color(0x6A5BFF, 0.55), color(0xFF5FA8, 0.18), color(0x0C0E1E, 0)] as CFArray,
    locations: [0, 0.45, 1])!
context.drawRadialGradient(
    glow, startCenter: CGPoint(x: 512, y: 500), startRadius: 0,
    endCenter: CGPoint(x: 512, y: 500), endRadius: 430, options: [])

// Mirrored waveform bars.
let heights: [CGFloat] = [0.20, 0.36, 0.58, 0.84, 1.0, 0.84, 0.58, 0.36, 0.20]
let barWidth: CGFloat = 46
let gap: CGFloat = 26
let maxHeight: CGFloat = 440
let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
let startX = 512 - totalWidth / 2

let bars = CGMutablePath()
for (index, factor) in heights.enumerated() {
    let height = max(barWidth, maxHeight * factor)
    let rect = CGRect(x: startX + CGFloat(index) * (barWidth + gap), y: 512 - height / 2,
                      width: barWidth, height: height)
    bars.addPath(CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
}

let barGradient = CGGradient(
    colorsSpace: space,
    colors: [color(0x5CDBFF), color(0x857AFF), color(0xFF62A8), color(0xFFA852)] as CFArray,
    locations: [0, 0.4, 0.75, 1])!

// Glow pass.
context.saveGState()
context.setShadow(offset: .zero, blur: 40, color: color(0x8A7CFF, 0.9))
context.addPath(bars)
context.setFillColor(color(0xFFFFFF, 0.25))
context.fillPath()
context.restoreGState()

// Gradient fill.
context.saveGState()
context.addPath(bars)
context.clip()
context.drawLinearGradient(
    barGradient, start: CGPoint(x: startX, y: 300), end: CGPoint(x: startX + totalWidth, y: 720), options: [])
context.restoreGState()

// Subtle top highlight on the tile.
let highlight = CGGradient(
    colorsSpace: space, colors: [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
context.drawLinearGradient(
    highlight, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 640), options: [])
context.restoreGState()

// Hairline border.
context.addPath(tilePath)
context.setStrokeColor(color(0xFFFFFF, 0.08))
context.setLineWidth(3)
context.strokePath()

guard let image = context.makeImage() else { fatalError("no image") }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("no png") }
try png.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
