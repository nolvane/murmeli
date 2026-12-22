#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// The rows' menus in `demo check` (#216, D-115; Murmeli's own menu since #228, D-128): what a right-click offers and does, the
/// … buttons' places and menus, and, in the Dictionary, VoiceOver's actions. A right-click is posted to the app as a real one, so
/// the menu opens on the unseen stage as it does on a screen.
extension DemoCheck {
    /// A right-click at a point of a window, from the app's event queue: the button comes up where it went down, so the menu
    /// opens at the pointer and stays open. Returns that menu, still open.
    static func rightClick(_ window: NSWindow, at point: NSPoint, control: Bool = false) async -> LookMenu? {
        LookMenu.shown?.close()
        clicks += 1
        let types: [NSEvent.EventType] = control ? [.leftMouseDown, .leftMouseUp] : [.rightMouseDown, .rightMouseUp]
        for type in types {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: control ? [.control] : [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                 context: nil, eventNumber: clicks, clickCount: 1,
                                                 pressure: type == .rightMouseDown || type == .leftMouseDown ? 1 : 0) else { return nil }
            NSApp.postEvent(event, atStart: false)
        }
        await pause(0.4)
        guard let menu = LookMenu.shown else { return nil }
        DemoMode.keepAlive.append(menu)
        return menu
    }

    /// A right-click into a table's row, closed again once read.
    static func rowMenu(of table: NSTableView, row: Int) async -> LookMenu? {
        guard let window = table.window, row < table.numberOfRows else { return nil }
        let rect = table.rect(ofRow: row)
        let menu = await rightClick(window, at: table.convert(NSPoint(x: rect.minX + 60, y: rect.midY), to: nil))
        menu?.close()
        return menu
    }

    /// The titles without the dividers; an item that is off ends in "(off)".
    static func titles(_ menu: LookMenu?) -> [String] {
        (menu?.entries ?? []).compactMap { entry in
            switch entry {
            case .divider: return nil
            case .title(let title): return title
            case .item(let item): return item.isOff ? "\(item.title) (off)" : item.title
            }
        }
    }

    /// #236, D-118, D-128: Delete or Remove is the last item, behind a divider, and drawn in the danger color.
    static func checkDestructive(_ menu: LookMenu?, _ part: String) {
        let entries = menu?.entries ?? []
        let red = entries.indices.filter { entries[$0].item?.isDestructive == true }
        if red.count != 1 { return fail(part, "menu", "\(red.count) Delete or Remove items, expected one") }
        let title = entries[red[0]].item?.title ?? ""
        if title.isEmpty { fail(part, "menu", "Delete or Remove has no title") }
        if red[0] != entries.count - 1 || (entries.count > 1 && entries[entries.count - 2] != .divider) {
            fail(part, "menu", "\"\(title)\" is not last behind a divider")
        }
    }

    /// #236: the Dictionary's … menu as its button builds it: Import… and Export…, the packs under their title with a checkmark,
    /// Open dictionary file and Show in Finder, and no empty row.
    static func checkDictionaryMore(packOn: Bool, editable: Bool, _ step: String) -> LookMenu? {
        guard let groups = RowMenuHooks.header["dictionary"] else {
            fail("dictionary", "more menu", "no … menu (\(step))")
            return nil
        }
        let menu = RowMenu(groups).make()
        DemoMode.keepAlive.append(menu)
        let items = menu.entries
        let pack = DictionaryPane.menuTitle(of: .developer)
        let expected = [String(localized: "Import…"), String(localized: "Export…"), String(localized: "Vocabulary packs"), pack,
                        String(localized: "Open dictionary file"), String(localized: "Show in Finder")]
        let shown = titles(menu).map { $0.replacingOccurrences(of: " (off)", with: "") }
        if shown != expected { fail("dictionary", "more menu", "\(step): \(shown)") }
        if shown.contains(where: \.isEmpty) { fail("dictionary", "more menu", "\(step): an empty row") }
        for (index, item) in items.enumerated() where item == .divider {
            if index == 0 || index == items.count - 1 || items[index - 1] == .divider {
                fail("dictionary", "more menu", "\(step): a divider at the edge or two in a row")
            }
        }
        if !items.contains(.title(String(localized: "Vocabulary packs"))) {
            fail("dictionary", "more menu", "\(step): the packs have no section title")
        }
        if let item = items.compactMap(\.item).first(where: { $0.title == pack }) {
            if item.isChecked != packOn { fail("dictionary", "more menu", "\(step): the pack's checkmark is \(String(describing: item.isChecked))") }
            if item.isOff == editable { fail("dictionary", "more menu", "\(step): the pack is \(item.isOff ? "off" : "on") to click") }
        }
        if items.first?.item?.isOff == editable { fail("dictionary", "more menu", "\(step): Import… is \(editable ? "off" : "on")") }
        return menu
    }

    /// The same apart from any list, also for an item that is off.
    static func checkRowMenuDestructive() {
        for off in [false, true] {
            let menu = RowMenu {
                [[RowAction(title: String(localized: "Copy"), key: .copy) {}],
                 [RowAction(title: String(localized: "Remove"), key: .delete, isOff: off, isDestructive: true) {}]]
            }.make()
            checkDestructive(menu, "menus")
        }
    }

    /// Chooses an item as a click on it does: the menu closes and the item runs.
    static func press(_ title: String, in menu: LookMenu?) -> Bool {
        guard let menu, let index = menu.entries.firstIndex(where: { $0.item?.title == title && $0.item?.isOff == false }) else { return false }
        menu.choose(index)
        return true
    }

    /// The Dictionary (AC11 to AC13, AC19): `table` shows words, at least four.
    static func checkDictionaryMenu(_ table: DictionaryTableView, store: DictionaryStore) async {
        let edit = String(localized: "Edit"), copy = String(localized: "Copy"), delete = String(localized: "Delete")
        table.deselectAll(nil)
        var items = await rowMenu(of: table, row: 1)
        if titles(items) != [edit, copy, delete] { fail("dictionary", "menu", "a word offers \(titles(items))") }
        if table.selectedRowIndexes != IndexSet(integer: 1) { fail("dictionary", "menu", "a right-click did not choose the row") }
        // Three chosen: the menu acts on all of them, and one Undo brings them back.
        table.selectRowIndexes(IndexSet(0..<3), byExtendingSelection: false)
        items = await rowMenu(of: table, row: 1)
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
        if let button = table.rowView(atRow: 1, makeIfNecessary: false)?.subviews.first(where: { $0 is NSButton && !$0.isHidden }) as? NSButton {
            await checkMoreButtonMenu(button, "dictionary")
        } else { fail("dictionary", "menu", "no … button on the chosen row") }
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
        items = await rowMenu(of: table, row: 2)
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
        var items = await rowMenu(of: table, row: 1)
        if titles(items) != [show, share, delete] { fail("notes", "menu", "a note offers \(titles(items))") }
        checkDestructive(items, "notes")
        if table.selectedRowIndexes != IndexSet(integer: 1) { fail("notes", "menu", "a right-click did not choose the note") }
        await pause(0.3)
        checkMoreButtons(table, "notes")
        table.selectRowIndexes(IndexSet(0..<2), byExtendingSelection: false)
        items = await rowMenu(of: table, row: 0)
        let two = String(localized: "Delete \(2) notes")
        if titles(items) != ["\(show) (off)", "\(share) (off)", two] { fail("notes", "menu", "two notes offer \(titles(items))") }
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        await pause(0.3)
    }

    /// A right-click on a SwiftUI row, on the view that takes its right-clicks; closed again once read.
    static func rowMenu(at index: Int, in window: NSWindow) async -> LookMenu? {
        let catchers = views(of: RowClicks.Catcher.self, in: window.contentView)
            .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
        guard catchers.indices.contains(index) else { return nil }
        let catcher = catchers[index]
        let menu = await rightClick(window, at: catcher.convert(NSPoint(x: catcher.bounds.midX, y: catcher.bounds.midY), to: nil))
        menu?.close()
        return menu
    }

    /// History (AC11, AC14): its rows are no table of macOS's, so the arrow keys, Delete and ⌘C are its own.
    static func checkHistoryMenu(_ window: NSWindow, store: HistoryStore, undo: UndoMessages) async {
        let copy = String(localized: "Copy"), delete = String(localized: "Delete")
        let items = await rowMenu(at: 0, in: window)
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
#endif
