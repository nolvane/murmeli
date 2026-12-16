import AppKit
import MurmeliKit

/// The design system's text field in a table row (#231, D-125), behind a cell's field while it is edited: the page's ground
/// with 8 pt corners, Increase Contrast's line, and the 2 pt accent ring 2 pt outside it, as `lookField(inRow: true)` draws
/// it in SwiftUI. Its frame is the ring's outer edge; it takes no clicks.
final class RowFieldGround: NSView {
    /// From the text to the ground's edge: as much as a table's first column has room for (`DictionaryTable.textInset`),
    /// so the ring stays inside the table and the text doesn't move.
    static let padding: CGFloat = 8
    /// From the ground to the ring's outer edge.
    static var ring: CGFloat { FocusRing.width + FocusRing.gap }

    private var contrastWatch: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        // Increase Contrast's line comes and goes without an appearance change.
        contrastWatch = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.needsDisplay = true } }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { if let contrastWatch { NSWorkspace.shared.notificationCenter.removeObserver(contrastWatch) } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let out = Self.ring
        let ground = bounds.insetBy(dx: out, dy: out)
        let radius = DesignScale.controlRadius
        let shape = NSBezierPath(roundedRect: ground, xRadius: radius, yRadius: radius)
        NSColor.look(.surfaceContent).setFill()
        shape.fill()
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            NSColor.look(.separator).setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
        let half = FocusRing.width / 2
        let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: half, dy: half),
                                xRadius: radius + out - half, yRadius: radius + out - half)
        NSColor.look(.accent).setStroke()
        ring.lineWidth = FocusRing.width
        ring.stroke()
    }
}

/// A table cell's text field that says when it becomes editable, so its cell shows the field's ground exactly then (#231).
final class RowField: NSTextField {
    var editableChanged: (Bool) -> Void = { _ in }

    override class var cellClass: AnyClass? {
        get { RowFieldCell.self }
        set {}
    }

    override var isEditable: Bool {
        didSet { if isEditable != oldValue { editableChanged(isEditable) } }
    }
}

/// While its field is edited, macOS's text editor draws no ground of its own over the field's (in dark mode it would show a
/// darker box inside it).
final class RowFieldCell: NSTextFieldCell {
    // AppKit turns the editor's ground on while it sets the editor up, so it is turned off once that is done.
    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?,
                         start selStart: Int, length selLength: Int) {
        super.select(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
        textObj.drawsBackground = false
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, event: event)
        textObj.drawsBackground = false
    }
}
