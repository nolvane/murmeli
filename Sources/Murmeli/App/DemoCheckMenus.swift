import AppKit
import MurmeliKit
import SwiftUI

/// The rows' menus in `demo check` (#216, D-115): what a right-click offers and does, the … buttons' places and, in the Dictionary,
/// VoiceOver's actions. The … button's menu itself isn't opened: a menu that opens tracks the mouse until it closes.
extension DemoCheck {
    /// A right-click into a table's row, as macOS asks the table for its menu.
    static func rowMenu(of table: NSTableView, row: Int) -> [NSMenuItem] {
        guard let window = table.window, row < table.numberOfRows else { return [] }
        let rect = table.rect(ofRow: row)
        let point = table.convert(NSPoint(x: rect.minX + 60, y: rect.midY), to: nil)
        guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let menu = table.menu(for: event) as? RowMenu else { return [] }
        menu.menuNeedsUpdate(menu)
        // Kept: an item doesn't keep its menu.
        DemoMode.keepAlive.append(menu)
        return menu.items
    }

    /// The titles without the dividers; one that is off ends in "(off)".
    static func titles(_ items: [NSMenuItem]) -> [String] {
        items.filter { !$0.isSeparatorItem }.map { $0.isEnabled ? $0.title : "\($0.title) (off)" }
    }

    /// #236, D-118: Delete or Remove is the last item, behind a divider, with its whole title in the menu's own colors, under the
    /// pointer and after it: macOS 27 kept a red title red on the accent color, where it couldn't be read.
    static func checkDestructive(_ items: [NSMenuItem], _ part: String) {
        let red = items.compactMap { $0 as? RowMenu.Item }.filter(\.isDestructive)
        if red.count != 1 { return fail(part, "menu", "\(red.count) Delete or Remove items, expected one") }
        let item = red[0], title = item.title
        if title.isEmpty { fail(part, "menu", "Delete or Remove has no title") }
        if item !== items.last || (items.count > 1 && items[items.count - 2].isSeparatorItem == false) {
            fail(part, "menu", "\"\(title)\" is not last behind a divider")
        }
        if let text = item.attributedTitle, text.length > 0, text.attribute(.foregroundColor, at: 0, effectiveRange: nil) != nil {
            fail(part, "menu", "\"\(title)\" has a color of its own")
        }
        guard let menu = item.menu else { return fail(part, "menu", "\"\(title)\" has no menu") }
        for _ in 0..<3 {
            for pointed in [item, nil] as [NSMenuItem?] {
                menu.delegate?.menu?(menu, willHighlight: pointed)
                if item.title != title || (item.attributedTitle.map { $0.string != title } ?? false) {
                    fail(part, "menu", "\"\(title)\" changed to \"\(item.attributedTitle?.string ?? item.title)\" under the pointer")
                }
            }
        }
    }

    /// #236: the Dictionary's … menu as its button builds it: Import… and Export…, the packs under their title with a checkmark,
    /// Open dictionary file and Show in Finder, and no empty row.
    static func checkDictionaryMore(packOn: Bool, editable: Bool, _ step: String) -> [NSMenuItem] {
        guard let groups = RowMenuHooks.header["dictionary"] else {
            fail("dictionary", "more menu", "no … menu (\(step))")
            return []
        }
        let menu = RowMenu(groups)
        menu.menuNeedsUpdate(menu)
        DemoMode.keepAlive.append(menu)
        let items = menu.items
        let pack = DictionaryPane.menuTitle(of: .developer)
        let expected = [String(localized: "Import…"), String(localized: "Export…"), String(localized: "Vocabulary packs"), pack,
                        String(localized: "Open dictionary file"), String(localized: "Show in Finder")]
        let shown = items.filter { !$0.isSeparatorItem }.map(\.title)
        if shown != expected { fail("dictionary", "more menu", "\(step): \(shown)") }
        if items.contains(where: { !$0.isSeparatorItem && $0.title.isEmpty }) { fail("dictionary", "more menu", "\(step): an empty row") }
        for (index, item) in items.enumerated() where item.isSeparatorItem {
            if index == 0 || index == items.count - 1 || items[index - 1].isSeparatorItem {
                fail("dictionary", "more menu", "\(step): a divider at the edge or two in a row")
            }
        }
        if items.first(where: { $0.title == String(localized: "Vocabulary packs") })?.isSectionHeader != true {
            fail("dictionary", "more menu", "\(step): the packs have no section title")
        }
        if let item = items.first(where: { $0.title == pack }) {
            if item.state != (packOn ? .on : .off) { fail("dictionary", "more menu", "\(step): the pack's checkmark is \(item.state == .on)") }
            if item.isEnabled != editable { fail("dictionary", "more menu", "\(step): the pack is \(item.isEnabled ? "on" : "off") to click") }
        }
        if items.first?.isEnabled != editable { fail("dictionary", "more menu", "\(step): Import… is \(editable ? "off" : "on")") }
        return items
    }

    /// The same apart from any list, also for an item that is off.
    static func checkRowMenuHighlight() {
        for off in [false, true] {
            let menu = RowMenu {
                [[RowAction(title: String(localized: "Copy"), key: .copy) {}],
                 [RowAction(title: String(localized: "Remove"), key: .delete, isOff: off, isDestructive: true) {}]]
            }
            menu.menuNeedsUpdate(menu)
            checkDestructive(menu.items, "menus")
        }
    }

    static func press(_ title: String, in items: [NSMenuItem]) -> Bool {
        guard let item = items.first(where: { $0.title == title && $0.isEnabled }), let action = item.action else { return false }
        return NSApp.sendAction(action, to: item.target, from: item)
    }

    /// The Dictionary (AC11 to AC13, AC19): `table` shows words, at least four.
    static func checkDictionaryMenu(_ table: DictionaryTableView, store: DictionaryStore) async {
        let edit = String(localized: "Edit"), copy = String(localized: "Copy"), delete = String(localized: "Delete")
        table.deselectAll(nil)
        var items = rowMenu(of: table, row: 1)
        if titles(items) != [edit, copy, delete] { fail("dictionary", "menu", "a word offers \(titles(items))") }
        if table.selectedRowIndexes != IndexSet(integer: 1) { fail("dictionary", "menu", "a right-click did not choose the row") }
        // Three chosen: the menu acts on all of them, and one Undo brings them back.
        table.selectRowIndexes(IndexSet(0..<3), byExtendingSelection: false)
        items = rowMenu(of: table, row: 1)
        let deleteThree = String(localized: "Delete \(3) words")
        if titles(items) != ["\(edit) (off)", copy, deleteThree] { fail("dictionary", "menu", "three words offer \(titles(items))") }
        checkDestructive(items, "dictionary")
        let before = store.dictionary.terms
        if !press(deleteThree, in: items) { fail("dictionary", "menu", "\"\(deleteThree)\" did nothing") }
        await pause(0.5)
        if store.dictionary.terms.count != before.count - 3 { fail("dictionary", "menu", "\"\(deleteThree)\" left \(store.dictionary.terms.count)") }
        table.undoManager?.undo()
        await pause(0.5)
        if store.dictionary.terms != before { fail("dictionary", "menu", "one Undo did not bring back all three words") }
        // Every row's … button only under the pointer and while chosen, over a place without text.
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        await pause(0.2)
        checkMoreButtons(table, "dictionary")
        // VoiceOver has the same.
        let spoken = (table.rowView(atRow: 1, makeIfNecessary: true) as? LookRowView)?.accessibilityCustomActions()?.map(\.name) ?? []
        if spoken != [edit, copy, delete] { fail("dictionary", "menu", "VoiceOver's actions are \(spoken)") }
        // With the new row open, a right-click ends it, which takes the new row away and moves every row up: the menu is still
        // for the word that was clicked.
        guard let coordinator = table.delegate as? DictionaryTable.Coordinator else { return fail("dictionary", "menu", "no table") }
        table.deselectAll(nil)
        coordinator.addRow()
        await pause(0.4)
        let clicked = word(in: table, row: 2)
        items = rowMenu(of: table, row: 2)
        await pause(0.4)
        let chosen = table.selectedRowIndexes.first.map { word(in: table, row: $0) }
        if clicked == nil || chosen != clicked || table.selectedRowIndexes.count != 1 {
            fail("dictionary", "menu", "with the new row open, a right-click on \(clicked ?? "nothing") chose \(chosen.flatMap { $0 } ?? "nothing")")
        }
    }

    /// The text of a dictionary row's first cell.
    private static func word(in table: NSTableView, row: Int) -> String? {
        guard let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) else { return nil }
        return views(of: NSTextField.self, in: cell).first?.stringValue
    }

    /// The … button shows on chosen rows only (the pointer is nowhere), inside the row, and no text lies under it.
    static func checkMoreButtons(_ table: NSTableView, _ part: String) {
        table.enumerateAvailableRowViews { row, number in
            let button = row.subviews.first { $0 is NSButton && !$0.isHidden }
            if (button != nil) != row.isSelected { fail(part, "menu", "row \(number): … shows \(button != nil), chosen \(row.isSelected)") }
            guard let button else { return }
            if !row.bounds.contains(button.frame) { fail(part, "menu", "the … button is cut: \(button.frame) in \(row.bounds)") }
            for field in views(of: NSTextField.self, in: row) where !field.isHiddenOrHasHiddenAncestor {
                if field.convert(field.bounds, to: row).insetBy(dx: 1, dy: 1).intersects(button.frame) {
                    fail(part, "menu", "the … button covers \"\(field.stringValue)\"")
                }
            }
        }
    }

    /// Notes (AC11 to AC13).
    static func checkNotesMenu(_ table: NSTableView) async {
        let show = String(localized: "Show in Finder"), share = String(localized: "Share…"), delete = String(localized: "Delete")
        table.deselectAll(nil)
        var items = rowMenu(of: table, row: 1)
        if titles(items) != [show, share, delete] { fail("notes", "menu", "a note offers \(titles(items))") }
        checkDestructive(items, "notes")
        if table.selectedRowIndexes != IndexSet(integer: 1) { fail("notes", "menu", "a right-click did not choose the note") }
        await pause(0.3)
        checkMoreButtons(table, "notes")
        table.selectRowIndexes(IndexSet(0..<2), byExtendingSelection: false)
        items = rowMenu(of: table, row: 0)
        let two = String(localized: "Delete \(2) notes")
        if titles(items) != ["\(show) (off)", "\(share) (off)", two] { fail("notes", "menu", "two notes offer \(titles(items))") }
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        await pause(0.3)
    }

    /// A right-click on a SwiftUI row, as macOS asks the view that takes its right-clicks for its menu.
    static func rowMenu(at index: Int, in window: NSWindow) -> [NSMenuItem] {
        let catchers = views(of: RowClicks.Catcher.self, in: window.contentView)
            .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
        guard catchers.indices.contains(index) else { return [] }
        let catcher = catchers[index]
        let point = catcher.convert(NSPoint(x: catcher.bounds.midX, y: catcher.bounds.midY), to: nil)
        guard let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let menu = catcher.menu(for: event) as? RowMenu else { return [] }
        menu.menuNeedsUpdate(menu)
        DemoMode.keepAlive.append(menu)
        return menu.items
    }

    /// History (AC11, AC14): its rows are no table of macOS's, so the arrow keys, Delete and ⌘C are its own.
    static func checkHistoryMenu(_ window: NSWindow, store: HistoryStore, undo: UndoMessages) async {
        let copy = String(localized: "Copy"), delete = String(localized: "Delete")
        let items = rowMenu(at: 0, in: window)
        if titles(items) != [copy, delete] { fail("history", "menu", "a dictation offers \(titles(items))") }
        checkDestructive(items, "history")
        let before = store.history
        if !press(delete, in: items) { fail("history", "menu", "\"\(delete)\" did nothing") }
        await pause(0.4)
        if store.history.entries.count != before.entries.count - 1 { fail("history", "menu", "\"\(delete)\" left \(store.history.entries.count)") }
        undo.undoShown()
        await pause(0.3)
        if store.history != before { fail("history", "menu", "Undo after the menu's Delete brought back something else") }
        // A click on the first dictation, then Down and Delete: the second one goes.
        guard let first = views(of: RowClicks.Catcher.self, in: window.contentView)
            .max(by: { $0.convert($0.bounds, to: nil).maxY < $1.convert($1.bounds, to: nil).maxY }) else { return fail("history", "menu", "no rows") }
        await clickThroughApp(window, at: first.convert(NSPoint(x: first.bounds.maxX - 4, y: first.bounds.maxY - 4), to: nil))
        func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) async {
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                window.sendEvent(event)
            }
            await pause(0.3)
        }
        await key(125, String(UnicodeScalar(NSDownArrowFunctionKey)!), [.function, .numericPad])
        let second = before.entries.dropFirst().first
        await key(51, "\u{7F}")
        if store.history.entries.contains(where: { $0.id == second?.id }) || store.history.entries.count != before.entries.count - 1 {
            fail("history", "keys", "a click, Down and Delete did not delete the second dictation")
        }
        undo.undoShown()
        await pause(0.3)
        if store.history != before { fail("history", "keys", "Undo after the Delete key brought back something else") }
        // The delete chose the one after it, which Undo leaves chosen; Up goes back to the second, and Delete takes it again.
        // (⌘C goes through the Edit menu, which the checks don't have.)
        await key(126, String(UnicodeScalar(NSUpArrowFunctionKey)!), [.function, .numericPad])
        await key(51, "\u{7F}")
        if store.history.entries.contains(where: { $0.id == second?.id }) || store.history.entries.count != before.entries.count - 1 {
            fail("history", "keys", "after Undo, Up and Delete did not delete the second dictation")
        }
        undo.undoShown()
        await pause(0.3)
        if store.history != before { fail("history", "keys", "Undo after Up and Delete brought back something else") }
    }

    /// A click as the app gets a real one: from its event queue, so `NSApp.currentEvent` is the click and local event monitors
    /// see its mouse-up, which `RowClicks` waits for to choose a row. `clickInFront` hands the events to the window directly.
    static func clickThroughApp(_ window: NSWindow, at point: NSPoint) async {
        clicks += 1
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: clicks, clickCount: 1,
                               pressure: type == .leftMouseDown ? 1 : 0)
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return }
        (window as? PagedWindow)?.actsInFront = true
        NSApp.postEvent(down, atStart: false)
        NSApp.postEvent(up, atStart: false)
        await pause(0.5)
        (window as? PagedWindow)?.actsInFront = false
    }
}
