import AppKit
import MurmeliKit

extension DemoCheck {
    /// #229 (D-120): a note's lines as wide as the note, and the list's edge dragged, limited, kept, reset and changed with
    /// VoiceOver's actions. Ends on History, as the checks before it do, so the next one shows Notes afresh.
    static func checkNotesWidth(_ main: DemoMode.SampleMain, settings: AppSettings) async {
        await checkNotesWidthSteps(main, settings: settings)
        main.model.section = .history
        await pause(0.3)
    }

    private static func checkNotesWidthSteps(_ main: DemoMode.SampleMain, settings: AppSettings) async {
        // 260 pt on a new installation, kept across a restart, and this Mac's own: never synced.
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.notes-width")
        let fresh = AppSettings(defaults: defaults)
        if fresh.notesListWidth != Double(NotesListWidth.standard) {
            fail("notes", "width", "a new installation's list is \(fresh.notesListWidth) pt")
        }
        fresh.notesListWidth = 420
        if AppSettings(defaults: defaults).notesListWidth != 420 { fail("notes", "width", "the list's width isn't kept across a restart") }
        if settings.syncedValues()["notesListWidth"] != nil { fail("notes", "width", "the list's width is synced to other Macs") }

        guard let window = main.controller.window else { return fail("notes", "width", "no window") }
        let usual = window.frame
        let stored = settings.notesListWidth
        defer {
            settings.notesListWidth = stored
            window.setFrame(usual, display: true)
        }
        settings.notesListWidth = Double(NotesListWidth.standard)
        // #276 (D-137): the window opens at its larger default size, and at it the list shows a meeting's title whole.
        if let size = window.contentView?.bounds.size, size != MainWindowView.size {
            fail("notes", "default size", "the window opens at \(size), not \(MainWindowView.size)")
        }
        main.model.section = .meetings
        await pause(1)
        let titles = views(of: NSTextField.self, in: window.contentView).filter { $0.stringValue.hasPrefix("Besprechung in FaceTime") }
        if titles.isEmpty { fail("notes", "default size", "no meeting title in the list") }
        for title in titles where title.attributedStringValue.size().width > title.frame.width + 0.5 {
            fail("notes", "default size", "\"\(title.stringValue)\" is cut: \(Int(title.attributedStringValue.size().width)) pt in \(Int(title.frame.width)) pt")
        }
        main.model.section = .history
        await pause(0.3)
        main.model.section = .notes
        await pause(1)
        guard let table = views(of: NSTableView.self, in: window.contentView).first else { return fail("notes", "width", "no list") }
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        await pause(0.6)
        let left = DesignScale.sidebarWidth + 1
        func listWidth() -> CGFloat? { UIProbe.frames["notes.list"]?["list"]?.width }
        func note() -> NoteTextViewWithCopy? { views(of: NoteTextViewWithCopy.self, in: window.contentView).first }
        func checkLines(_ part: String) {
            guard let note = note(), let container = note.textContainer, let scroll = note.enclosingScrollView,
                  let list = listWidth(), let page = window.contentView?.bounds.width else {
                return fail("notes", part, "no note or list shown")
            }
            let area = page - left - list - NotesListWidth.separator
            if abs(container.size.width - (note.bounds.width - 2 * NoteTextViewWithCopy.side)) > 1 || scroll.frame.width < area - 1 {
                fail("notes", part, "lines \(Int(container.size.width)) pt wide in a note area of \(Int(area)) pt")
            }
        }
        checkLines("lines")
        // Wider: the lines follow (no 470 pt cap), keeping the selection.
        if let note = note() {
            note.setSelectedRange(NSRange(location: 2, length: 3))
            window.setContentSize(NSSize(width: 1_400, height: 700))
            await pause(0.5)
            checkLines("lines wide")
            if (note.textContainer?.size.width ?? 0) <= 470 { fail("notes", "lines wide", "the lines still stop at 470 pt") }
            if note.selectedRange() != NSRange(location: 2, length: 3) {
                fail("notes", "lines wide", "the selection moved when the window grew: \(note.selectedRange())")
            }
        }

        guard let handle = views(of: NotesSplitHandleView.self, in: window.contentView).first,
              let content = window.contentView, let frameView = content.superview else {
            return fail("notes", "width", "no edge to drag")
        }
        // A click reaches the edge on the line and a few points either side of it.
        let edge = handle.convert(handle.bounds, to: nil)
        for dx: CGFloat in [-3, 0, 3] {
            let hit = content.hitTest(frameView.convert(NSPoint(x: edge.midX + dx, y: edge.midY), from: nil))
            if hit !== handle { fail("notes", "width", "a click \(Int(dx)) pt from the line reaches \(hit.map { String(describing: type(of: $0)) } ?? "nothing")") }
        }
        func event(_ type: NSEvent.EventType, x: CGFloat, clicks: Int = 1) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: edge.midY), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                               eventNumber: 0, clickCount: clicks, pressure: 1)
        }
        func drag(by dx: CGFloat) async {
            let x = handle.convert(handle.bounds, to: nil).midX
            if let down = event(.leftMouseDown, x: x), let move = event(.leftMouseDragged, x: x + dx), let up = event(.leftMouseUp, x: x + dx) {
                handle.mouseDown(with: down)
                handle.mouseDragged(with: move)
                handle.mouseUp(with: up)
            }
            await pause(0.4)
        }
        func expect(_ width: CGFloat, stored: CGFloat? = nil, _ part: String) {
            if listWidth() != width || settings.notesListWidth != Double(stored ?? width) {
                fail("notes", part, "the list is \(listWidth().map { "\(Int($0))" } ?? "missing") pt, stored \(Int(settings.notesListWidth)), expected \(Int(width))")
            }
        }
        await drag(by: -100)
        expect(NotesListWidth.standard - 100, "dragged narrower")
        checkLines("lines after a drag")
        await drag(by: 300)
        expect(NotesListWidth.widest, "dragged past the widest")
        await drag(by: -400)
        expect(NotesListWidth.narrowest, "dragged past the narrowest")
        if handle.accessibilityRole() != .splitter || (handle.accessibilityValue() as? NSNumber)?.doubleValue != 200 {
            fail("notes", "width", "VoiceOver finds no splitter with the list's width")
        }
        _ = handle.accessibilityPerformIncrement()
        await pause(0.3)
        expect(220, "VoiceOver's increment")
        await drag(by: 200)
        expect(420, "dragged again")
        main.model.section = .history
        await pause(0.3)
        main.model.section = .notes
        await pause(0.8)
        expect(420, "after another section")
        // The smallest window: the list shrinks to leave the note 320 pt, and gets its width back after.
        window.setContentSize(window.contentMinSize)
        await pause(0.5)
        let page = (window.contentView?.bounds.width ?? 0) - left
        expect(NotesListWidth.shown(stored: 420, page: page), stored: 420, "smallest window")
        checkLines("lines smallest")
        window.setContentSize(NSSize(width: 1_180, height: 700))
        await pause(0.5)
        expect(420, "wide again")
        // A double-click puts the standard width back.
        let x = handle.convert(handle.bounds, to: nil).midX
        if let down = event(.leftMouseDown, x: x, clicks: 2) { handle.mouseDown(with: down) }
        await pause(0.4)
        expect(NotesListWidth.standard, "double-click")
    }
}
