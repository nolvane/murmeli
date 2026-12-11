// Draws the app icon (#130, D-69): the marmot of docs/design/icon-light.svg at 1024×1024, and the version for 32 px
// and below (docs/design/icon-small-light.svg, one whistle bar, no eye). Run through scripts/make-icon.sh, which also
// builds the .icns. The SVGs are the reference drawn in this repository; macOS renders them.
//   swift scripts/make-icon.swift <svg> <png> <pixels>
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 4, let pixels = Int(arguments[3]) else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <svg> <png> <pixels>\n".utf8))
    exit(2)
}
guard let svg = NSImage(contentsOf: URL(fileURLWithPath: arguments[1])) else {
    FileHandle.standardError.write(Data("cannot read \(arguments[1])\n".utf8))
    exit(1)
}
guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
    .retagging(with: .sRGB)
else {
    FileHandle.standardError.write(Data("cannot make a \(pixels) px bitmap\n".utf8))
    exit(1)
}
bitmap.size = NSSize(width: pixels, height: pixels)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSGraphicsContext.current?.imageInterpolation = .high
svg.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
NSGraphicsContext.restoreGraphicsState()
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("cannot encode the PNG\n".utf8))
    exit(1)
}
try png.write(to: URL(fileURLWithPath: arguments[2]))
