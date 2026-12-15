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
        didSet {
            guard hovered != oldValue else { return }
            needsDisplay = true
            showMore()
        }
    }
    override var isSelected: Bool { didSet { if isSelected != oldValue { showMore() } } }
    /// What the row can do (#216, D-115): a … button with it shows at the row's right end under the pointer and while the row is
    /// chosen, in a place the cells leave free, and VoiceOver has the same actions.
    private var actions: ((LookRowView) -> [[RowAction]])?
    /// Chooses the row before its menu opens.
    private var choose: (LookRowView) -> Void = { _ in }
    private var more: NSButton?
    private var moreInset: CGFloat?
    /// The room a table's cells leave at the right end for the … button.
    static let moreRoom: CGFloat = 34
    private var keyboardWatch: AnyCancellable?

    /// A row for a table's delegate, reused as its cells are.
    /// `moreInset` is the … button's distance from the row's right end, apart from where its ground ends.
    static func row(in table: NSTableView, left: CGFloat = 0, right: CGFloat = 0, lineStart: CGFloat? = nil,
                    lineEnd: CGFloat = 0, moreInset: CGFloat? = nil, choose: @escaping (LookRowView) -> Void = { _ in },
                    actions: ((LookRowView) -> [[RowAction]])? = nil) -> LookRowView {
        let row = table.makeView(withIdentifier: identifier, owner: nil) as? LookRowView ?? LookRowView()
        row.identifier = identifier
        row.insets = (left, right)
        row.lineStart = lineStart
        row.lineEnd = lineEnd
        row.choose = choose
        row.moreInset = moreInset
        row.actions = actions
        row.hovered = false
        // A reused row may have a … button from its last place, which this one (the new row, say) doesn't have.
        row.showMore()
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

    /// The … button, made once the row is first pointed at or chosen.
    private func showMore() {
        let shows = actions != nil && (hovered || isSelected)
        if shows, more == nil {
            let button = NSButton(image: NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil) ?? NSImage(),
                                  target: self, action: #selector(openMenu))
            button.isBordered = false
            // As the SwiftUI rows' … button (`.look(.symbol)`).
            button.contentTintColor = .look(.textSecondary)
            button.toolTip = String(localized: "More")
            button.setAccessibilityLabel(String(localized: "More"))
            button.refusesFirstResponder = true
            addSubview(button)
            more = button
        }
        more?.isHidden = !shows
        needsLayout = true
    }

    /// The table puts its cells in after the button, so the button goes back on top.
    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        if let more, subview !== more, subviews.last !== more { addSubview(more, positioned: .above, relativeTo: nil) }
    }

    override func layout() {
        super.layout()
        let side: CGFloat = 26
        more?.frame = NSRect(x: bounds.maxX - (moreInset ?? max(insets.right, 4)) - side, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
    }

    @objc private func openMenu() {
        guard let more, let actions else { return }
        choose(self)
        RowMenu { [weak self] in self.map(actions) ?? [] }.open(below: more)
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let actions else { return super.accessibilityCustomActions() }
        return actions(self).joined().filter { !$0.isOff }.map { action in
            NSAccessibilityCustomAction(name: action.title) {
                action.run()
                return true
            }
        }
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
