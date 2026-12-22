#if MURMELI_TOOLS
import AppKit
import MurmeliKit

/// The main window's frame and its pages' headers in `demo check` (#214, D-109). Dragging the window with the real pointer
/// and full screen itself are tried by hand.
extension DemoCheck {
    /// The middle of a probed control, as a point in the window; `fromTop` takes a point that far below its upper edge.
    static func point(_ mark: String, _ item: String, in window: NSWindow, fromTop: CGFloat? = nil) -> NSPoint? {
        guard let frame = UIProbe.frames[mark]?[item] else { return nil }
        return NSPoint(x: frame.midX, y: window.frame.height - (fromTop.map { frame.minY + $0 } ?? frame.midY))
    }

    /// The text field of the page's search.
    static func searchField(in window: NSWindow) -> NSTextField? {
        guard let point = point("page.search", "field", in: window) else { return nil }
        return views(of: NSTextField.self, in: window.contentView).first {
            $0.isEditable && $0.convert($0.bounds, to: nil).insetBy(dx: -40, dy: -8).contains(point)
        }
    }

    /// Types into the page's search as you do: SwiftUI's text follows the field's text-change notification.
    static func typeSearch(_ text: String, in window: NSWindow) -> Bool {
        guard let field = searchField(in: window) else { return false }
        field.stringValue = text
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        return true
    }

    /// A drawn color in the window, `x` and `y` from its top left.
    private static func drawn(_ window: NSWindow, x: CGFloat, y: CGFloat) -> SRGB? {
        guard let frameView = window.contentView?.superview else { return nil }
        // In sRGB whatever display the Mac has: its own profile would shift dark colors.
        let usual = window.colorSpace
        window.colorSpace = .sRGB
        defer { window.colorSpace = usual }
        let spot = NSRect(x: x, y: frameView.isFlipped ? y : frameView.bounds.height - y - 4, width: 4, height: 4)
        guard let image = frameView.bitmapImageRepForCachingDisplay(in: spot) else { return nil }
        frameView.cacheDisplay(in: spot, to: image)
        var pixel = [Int](repeating: 0, count: image.samplesPerPixel)
        image.getPixel(&pixel, atX: image.pixelsWide / 2, y: image.pixelsHigh / 2)
        let most = CGFloat((1 << image.bitsPerSample) - 1)
        guard pixel.count >= 3, !image.bitmapFormat.contains(.alphaFirst), !image.bitmapFormat.contains(.floatingPointSamples) else { return nil }
        return SRGB(red: CGFloat(pixel[0]) / most, green: CGFloat(pixel[1]) / most, blue: CGFloat(pixel[2]) / most)
    }

    /// Each click has its own number, as real ones do.
    static var clicks = 0

    /// A click as a window in front gets it. The check's windows are never in front (D-98), and there macOS drops the first
    /// click on anything but a button.
    static func clickInFront(_ window: NSWindow, at point: NSPoint) async {
        clicks += 1
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: clicks, clickCount: 1,
                               pressure: type == .leftMouseDown ? 1 : 0)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return }
        (window as? PagedWindow)?.actsInFront = true
        // A text field reads the mouse-up from the event queue, so it is queued first. A table's click gesture ends when the app
        // looks for its next event while no real button is down, so a mouse-up still queued goes to the window at once.
        NSApp.postEvent(up, atStart: true)
        window.sendEvent(down)
        if let left = NSApp.nextEvent(matching: .leftMouseUp, until: nil, inMode: .default, dequeue: true) { window.sendEvent(left) }
        await pause(0.4)
        (window as? PagedWindow)?.actsInFront = false
    }

    /// Every page has its name at the same place in the same size, on its own ground up to the window's top, with no title
    /// or toolbar of the window's, and nothing in its header is cut off, also at the smallest size (AC1 to AC3, AC7, AC9 to
    /// AC11, AC13, AC14, AC16).
    static func checkPageHeaders(_ main: DemoMode.SampleMain, settings: AppSettings) async {
        guard let window = main.controller.window else { return fail("main", "header", "no window") }
        let listWidth = settings.notesListWidth
        defer { settings.notesListWidth = listWidth }
        let usual = window.frame
        let page = DesignScale.sidebarWidth + 1
        var title: CGRect?, buttons: NSRect?
        let wanted: [MainSection: [String: [String]]] = [
            .history: ["page.search": ["field"], "page.more": ["menu"]],
            .notes: ["page.search": ["field"], "page.action": ["delete", "dictate", "new", "share"]],
            .meetings: ["page.search": ["field"], "page.action": ["delete", "dictate", "record", "share"]],
            .dictionary: ["page.search": ["field"], "page.main": ["add"], "page.more": ["menu"], "page.segments": ["kind"]],
            .statistics: ["page.segments": ["period"]],
        ]
        // The notes list at its narrowest too (#229): its header and rows still fit.
        for size in ["default", "smallest", "narrowest list"] {
            if size == "smallest" {
                window.setContentSize(window.contentMinSize)
                await pause(0.4)
            }
            if size == "narrowest list" { settings.notesListWidth = Double(NotesListWidth.narrowest) }
            for section in size == "narrowest list" ? [.notes, .meetings] : MainSection.app {
                main.model.section = section == .history ? .notes : .history
                await pause(0.3)
                UIProbe.reset()
                main.model.section = section
                await pause(0.6)
                let part = "header \(section.rawValue) \(size)"
                if window.title != section.title || window.titleVisibility != .hidden || !window.titlebarAppearsTransparent
                    || window.toolbar?.items.isEmpty != true {
                    fail("main", part, "the window shows a title or a toolbar of its own, or is not named \"\(section.title)\": \"\(window.title)\"")
                }
                guard let name = UIProbe.frames["page.title"]?[section.title] else {
                    fail("main", part, "no page title")
                    continue
                }
                if let title, abs(title.minX - name.minX) > 0.5 || abs(title.midY - name.midY) > 0.5 || abs(title.height - name.height) > 0.5 {
                    fail("main", part, "the title is at \(name), on the first page at \(title)")
                }
                title = title ?? name
                if abs(name.minX - page - DesignScale.pageMargin) > 0.5 || abs(name.midY - DesignScale.headerTop - DesignScale.controlHeight / 2) > 1 {
                    fail("main", part, "the title is at \(name), expected \(Int(DesignScale.pageMargin)) pt in and \(Int(DesignScale.headerTop)) pt down")
                }
                // Each function that was in a toolbar or a bottom bar, whole and inside the page.
                var firstLine: [CGRect] = [name]
                for (mark, items) in wanted[section] ?? [:] {
                    for item in items {
                        guard let frame = UIProbe.frames[mark]?[item] else {
                            fail("main", part, "\(mark) \(item) is missing")
                            continue
                        }
                        if frame.minX < page || frame.maxX > window.frame.width - 4 || frame.width < 20 {
                            fail("main", part, "\(mark) \(item) reaches from \(Int(frame.minX)) to \(Int(frame.maxX)) in a \(Int(window.frame.width)) pt window")
                        }
                        if abs(frame.midY - name.midY) < 10 { firstLine.append(frame) }
                    }
                }
                let line = firstLine.sorted { $0.minX < $1.minX }
                for (left, right) in zip(line, line.dropFirst()) where right.minX < left.maxX - 0.5 {
                    fail("main", part, "two things in the header overlap: \(left) and \(right)")
                }
                if let search = UIProbe.frames["page.search"]?["field"], search.width < (section == .notes || section == .meetings ? 120 : 139.5) {
                    fail("main", part, "the search is \(Int(search.width)) pt wide")
                }
                // The window's buttons sit in the sidebar and stay there.
                if let close = window.standardWindowButton(.closeButton) {
                    let frame = close.convert(close.bounds, to: nil).offsetBy(dx: 0, dy: -window.frame.height)
                    if let buttons, buttons != frame { fail("main", part, "the close button moved from \(buttons) to \(frame)") }
                    buttons = buttons ?? frame
                    if frame.minX < 0 || frame.maxX > DesignScale.sidebarWidth || -frame.midY > DesignScale.sidebarTop {
                        fail("main", part, "the close button is not in the sidebar's top: \(frame)")
                    }
                }
                if size == "narrowest list" {
                    // Each row's title and date inside the row, cut with an ellipsis.
                    for table in views(of: NSTableView.self, in: window.contentView) {
                        for field in views(of: NSTextField.self, in: table) where !field.stringValue.isEmpty {
                            let frame = field.convert(field.bounds, to: table)
                            if frame.maxX > table.bounds.width + 0.5 || field.lineBreakMode != .byTruncatingTail {
                                fail("main", part, "a row's \"\(field.stringValue)\" reaches \(Int(frame.maxX)) pt in a \(Int(table.bounds.width)) pt list")
                            }
                        }
                    }
                }
                guard size == "default" else { continue }
                // Flat grounds, the page's and the sidebar's, up to the top edge, in light and dark.
                for (name, dark) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
                    window.appearance = NSAppearance(named: name)
                    await pause(0.2)
                    for (ground, x) in [(DesignColor.surfaceContent, window.frame.width - 12), (.surfaceWindow, DesignScale.sidebarWidth - 12)] {
                        let color = drawn(window, x: x, y: 3), expected = ground.value(dark: dark).color
                        if color?.isClose(to: expected) != true {
                            fail("main", part, "\(dark ? "dark" : "light"): \(ground) is drawn \(String(describing: color)), expected \(expected)")
                        }
                    }
                }
                window.appearance = nil
            }
        }
        window.setFrame(usual, display: true)
        await pause(0.4)

        // A click on a control's upper edge works it: the clear title bar over the header takes none (AC9).
        await show(.history, in: main)
        for (edge, offset) in [("upper", 3), ("lower", DesignScale.controlHeight - 3)] {
            guard let point = point("page.search", "field", in: window, fromTop: offset) else { fail("main", "header", "no search field"); break }
            window.makeFirstResponder(nil)
            await clickInFront(window, at: point)
            guard let editor = window.firstResponder as? NSTextView else {
                fail("main", "header", "a click on the search's \(edge) edge did not put the cursor in")
                continue
            }
            // Esc clears what was typed, as in macOS's own search field.
            editor.insertText("zz", replacementRange: NSRange(location: NSNotFound, length: 0))
            await pause(0.3)
            let typed = searchField(in: window)?.stringValue
            if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53) {
                window.sendEvent(key)
            }
            await pause(0.3)
            if typed != "zz" || searchField(in: window)?.stringValue != "" {
                fail("main", "header", "Esc left \"\(searchField(in: window)?.stringValue ?? "no field")\" of \"\(typed ?? "no field")\" in the search")
            }
            window.makeFirstResponder(nil)
        }
        await show(.statistics, in: main)
        if let frame = UIProbe.frames["page.segments"]?["period"] ?? { fail("main", "header", "no period control"); return nil }() {
            click(window, at: NSPoint(x: frame.minX + frame.width * 0.4, y: window.frame.height - frame.minY - 4))
            await pause(0.4)
            if UIProbe.values["stats.period"] != StatsPeriod.month.rawValue {
                fail("main", "header", "a click on 30 days shows \(UIProbe.values["stats.period"] ?? "nothing")")
            }
        }
        // An empty spot of the header and the sidebar's top move the window (AC10).
        for (place, spot) in [("header", NSPoint(x: window.frame.width - 60, y: window.frame.height - 12)),
                              ("sidebar", NSPoint(x: DesignScale.sidebarWidth - 30, y: window.frame.height - 20))] {
            let hit = window.contentView?.superview?.hitTest(spot)
            if !(hit is WindowDragArea.Area) { fail("main", "drag", "the \(place)'s empty part is \(hit.map { String(describing: type(of: $0)) } ?? "nothing")") }
        }
        let options = window.delegate?.window?(window, willUseFullScreenPresentationOptions: []) ?? []
        if !options.contains([.fullScreen, .autoHideToolbar, .autoHideMenuBar]) {
            fail("main", "full screen", "the empty toolbar would stay as a bar over the page")
        }
        await show(.history, in: main)
    }

    private static func show(_ section: MainSection, in main: DemoMode.SampleMain) async {
        main.model.section = section == .history ? .notes : .history
        await pause(0.3)
        UIProbe.reset()
        main.model.section = section
        await pause(0.5)
    }

    /// The line under the header: none at the top, one once content is beneath, none again back at the top (AC12).
    static func checkHeaderLine(_ scroll: NSScrollView?, _ window: String, _ part: String) async {
        guard let scroll, let document = scroll.documentView, document.frame.height > scroll.contentView.bounds.height + 40 else {
            return fail(window, part, "nothing to scroll under the header")
        }
        for (offset, expected) in [(0.0, "none"), (30, "shown"), (0, "none")] {
            scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: offset))
            scroll.reflectScrolledClipView(scroll.contentView)
            await pause(0.3)
            if UIProbe.values["page.line"] != expected {
                fail(window, part, "scrolled by \(Int(offset)) the header's line is \(UIProbe.values["page.line"] ?? "unknown"), expected \(expected)")
            }
        }
    }

    /// A table's chosen row: light after a click, stronger after an arrow key, and its text keeps its color, also in a window
    /// that isn't in front, as here (#214, AC17, AC18).
    static func checkRowGrounds(_ table: NSTableView, in window: NSWindow, _ part: String, text: (Int) -> NSTextField?) async {
        func ground() -> DesignColor? {
            guard let row = table.selectedRowIndexes.first else { return nil }
            return (table.rowView(atRow: row, makeIfNecessary: true) as? LookRowView)?.ground
        }
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 3 else { return fail(part, "selection", "fewer than four rows in view") }
        // On the row's text, which takes a click also in a window that isn't in front; the space beside it waits for a window that is.
        guard let label = text(visible.location + 1) else { return fail(part, "selection", "no text in the second row") }
        await clickInFront(window, at: label.convert(NSPoint(x: label.bounds.minX + 20, y: label.bounds.midY), to: nil))
        if table.selectedRow != visible.location + 1 { fail(part, "selection", "a click selected row \(table.selectedRow)") }
        if ground() != .accentSoft { fail(part, "selection", "after a click the ground is \(ground().map { "\($0)" } ?? "none")") }
        if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: "\u{F701}",
                                      charactersIgnoringModifiers: "\u{F701}", isARepeat: false, keyCode: 125) {
            window.sendEvent(key)
        }
        await pause(0.3)
        if table.selectedRow != visible.location + 2 {
            return fail(part, "selection", "Down selected row \(table.selectedRow), with the keyboard in \(window.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing")")
        }
        if ground() != .accentSoftStrong { fail(part, "selection", "after an arrow key the ground is \(ground().map { "\($0)" } ?? "none")") }
        let color = text(table.selectedRow)?.textColor?.usingColorSpace(.sRGB)
        if color == nil || color != NSColor.look(.textPrimary).usingColorSpace(.sRGB) {
            fail(part, "selection", "the selected row's text is \(String(describing: color))")
        }
    }

    /// Every settings page has its name where the app's pages have it and its settings starting under it, as wide as the page
    /// up to 900 pt (#232, D-121), and after the window got narrower or wider it still scrolls to its last line (#215, AC5, AC6).
    static func checkSettingsColumn(_ main: DemoMode.SampleMain) async {
        guard let window = main.controller.window else { return fail("main", "settings column", "no window") }
        let usual = window.frame
        let left = DesignScale.sidebarWidth + 1
        for pane in SettingsWindowController.Pane.allCases {
            main.model.section = MainSection(pane)
            for width in [usual.width, MainWindowView.minimumSize.width, 1_180, 1_650] {
                window.setContentSize(NSSize(width: width, height: 560))
                await pause(0.4)
                let part = "settings column \(pane.rawValue) \(Int(width))"
                guard let page = main.settingsPages.shownPage, let column = UIProbe.frames["settings.column"]?["column"],
                      let name = UIProbe.frames["page.title"]?[pane.title] else {
                    fail("main", part, "no page, column or title")
                    continue
                }
                if abs(name.minX - left - DesignScale.pageMargin) > 0.5 || abs(name.midY - DesignScale.headerTop - DesignScale.controlHeight / 2) > 1 {
                    fail("main", part, "the title is at \(name)")
                }
                // Under the title, as wide as the page up to 900 pt, the extra space on the right (#232, D-121).
                let content = (window.contentView?.bounds.width ?? width) - left
                let wanted = min(DesignScale.settingsWidth, content - 2 * DesignScale.pageMargin)
                if abs(column.minX - name.minX) > 0.5 || abs(column.width - wanted) > 1 {
                    fail("main", part, "the settings are at \(column), expected \(Int(wanted)) pt from under the title in a page \(Int(content)) pt wide")
                }
                let needed = main.settingsPages.shownPageHeight, height = page.documentView?.frame.height ?? 0
                if height + 1 < needed || height > max(needed, page.frame.height) + 1 {
                    fail("main", part, "the page is \(height) pt tall, its settings need \(needed) pt")
                }
            }
        }
        window.setFrame(usual, display: true)
        main.model.section = .history
        await pause(0.3)
    }
}
#endif
