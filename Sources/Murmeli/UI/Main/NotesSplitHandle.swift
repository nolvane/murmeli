import AppKit
import MurmeliKit
import SwiftUI

/// The edge between the notes list and the note (#229, D-120): drag it to make the list wider or narrower, double-click it
/// for the standard width. VoiceOver finds it as a splitter and changes it with increment and decrement.
struct NotesSplitHandle: NSViewRepresentable {
    /// The list's width as shown.
    let width: CGFloat
    /// Stores a new width; the caller applies the limits.
    let setWidth: (CGFloat) -> Void

    func makeNSView(context: Context) -> NotesSplitHandleView {
        let view = NotesSplitHandleView()
        view.update(width: width, setWidth: setWidth)
        return view
    }

    func updateNSView(_ view: NotesSplitHandleView, context: Context) {
        view.update(width: width, setWidth: setWidth)
    }
}

final class NotesSplitHandleView: NSView {
    private(set) var width = NotesListWidth.standard
    private var setWidth: (CGFloat) -> Void = { _ in }
    /// Where a drag started, in the window, and the list's width then: the edge moves under the pointer.
    private var dragStart: (x: CGFloat, width: CGFloat)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    func update(width: CGFloat, setWidth: @escaping (CGFloat) -> Void) {
        self.width = width
        self.setWidth = setWidth
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount < 2 else {
            dragStart = nil
            setWidth(NotesListWidth.standard)
            return
        }
        dragStart = (event.locationInWindow.x, width)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        setWidth(dragStart.width + event.locationInWindow.x - dragStart.x)
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .splitter }
    override func accessibilityLabel() -> String? { String(localized: "Notes list width") }
    override func accessibilityValue() -> Any? { NSNumber(value: Double(width)) }

    override func accessibilityPerformIncrement() -> Bool {
        setWidth(width + NotesListWidth.step)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        setWidth(width - NotesListWidth.step)
        return true
    }
}
