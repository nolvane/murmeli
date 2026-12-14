import AppKit
import Combine
import MurmeliKit

/// A table's row with the selection of the design system (#213, D-108; #214, D-110) instead of macOS's full accent fill:
/// light violet when chosen, stronger while the arrow keys choose it, a quiet ground under the pointer. The text keeps its
/// color, so it stays readable, also while another app is in front.
final class LookRowView: NSTableRowView {
    private static let identifier = NSUserInterfaceItemIdentifier("look.row")

    /// How far the ground stays from the table's left and right edge.
    private var insets: (left: CGFloat, right: CGFloat) = (0, 0)
    /// Where the line under the row starts, or nil for a table that draws its own.
    private var lineStart: CGFloat?
    private var lineEnd: CGFloat = 0
    private var hovered = false {
        didSet { if hovered != oldValue { needsDisplay = true } }
    }
    private var keyboardWatch: AnyCancellable?

    /// A row for a table's delegate, reused as its cells are.
    static func row(in table: NSTableView, left: CGFloat = 0, right: CGFloat = 0, lineStart: CGFloat? = nil,
                    lineEnd: CGFloat = 0) -> LookRowView {
        let row = table.makeView(withIdentifier: identifier, owner: nil) as? LookRowView ?? LookRowView()
        row.identifier = identifier
        row.insets = (left, right)
        row.lineStart = lineStart
        row.lineEnd = lineEnd
        row.hovered = false
        return row
    }

    /// What the row is drawn on now, for `demo check` too.
    var ground: DesignColor? {
        RowGround.color(selected: isSelected, hovered: hovered, keyboard: LastInput.shared.isKeyboard && tableHasKeyboard)
    }

    private var tableHasKeyboard: Bool {
        var view = superview
        while let current = view, !(current is NSTableView) { view = current.superview }
        return view != nil && window?.firstResponder === view
    }

    /// `.normal` even when selected: AppKit would turn system colors light for its dark fill.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) { drawGround() }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if !isSelected { drawGround() }
        if let lineStart {
            NSColor.look(.separator).setFill()
            NSRect(x: lineStart, y: isFlipped ? bounds.maxY - 1 : 0, width: max(0, bounds.width - lineStart - lineEnd), height: 1).fill()
        }
    }

    private func drawGround() {
        guard let ground else { return }
        NSColor.look(ground).setFill()
        let place = NSRect(x: insets.left, y: 0, width: max(0, bounds.width - insets.left - insets.right), height: bounds.height)
        NSBezierPath(roundedRect: place, xRadius: DesignScale.controlRadius, yRadius: DesignScale.controlRadius).fill()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The stronger ground comes and goes with the last key or click.
        keyboardWatch = window == nil ? nil : LastInput.shared.$isKeyboard.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self, self.isSelected else { return }
                self.needsDisplay = true
            }
        hovered = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        // Scrolled away under a resting pointer: the old area went without saying that the pointer left.
        if hovered, let window, !bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) { hovered = false }
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
}
