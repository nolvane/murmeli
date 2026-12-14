import AppKit
import MurmeliKit

/// A table's row with the light selection of the design system (#213, D-108) instead of macOS's full accent fill: the text
/// keeps its color, so it stays readable, also while another app is in front.
final class LookRowView: NSTableRowView {
    private static let identifier = NSUserInterfaceItemIdentifier("look.row")

    /// 0 for a table whose rows run from edge to edge.
    var inset: CGFloat = 0

    /// A row for a table's delegate, reused as its cells are.
    static func row(in table: NSTableView, inset: CGFloat = 0) -> LookRowView {
        let row = table.makeView(withIdentifier: identifier, owner: nil) as? LookRowView ?? LookRowView()
        row.identifier = identifier
        row.inset = inset
        return row
    }

    /// `.normal` even when selected: AppKit would turn system colors light for its dark fill.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.look(.accentSoft).setFill()
        if inset > 0 {
            NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: 0), xRadius: DesignScale.controlRadius,
                         yRadius: DesignScale.controlRadius).fill()
        } else {
            bounds.fill()
        }
    }
}
