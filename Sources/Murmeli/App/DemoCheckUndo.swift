#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// Undo after a delete in `demo check` (#216, D-114): the message, its button and ⌘Z, on real files in temporary folders.
extension DemoCheck {
    /// History: out of the file at once, back with its time and app to its old place, never twice, and not after the page was
    /// left or the history was turned off.
    static func checkHistoryUndo(settings: AppSettings) async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-undo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(retention: .week, directory: folder)
        for (index, text) in ["Erster Satz", "Zweiter Satz", "Dritter Satz"].enumerated() {
            store.add(text, appName: index == 1 ? "Mail" : nil, appBundleID: index == 1 ? "com.apple.mail" : nil)
        }
        let original = settings.historyRetention
        settings.historyRetention = .week
        defer { settings.historyRetention = original }
        let controller = HostingWindowController(title: String(localized: "History"), size: NSSize(width: 640, height: 480),
                                                 minimumSize: NSSize(width: 460, height: 360)) {
            HistoryView(history: store, settings: settings, copy: { _ in })
        }
        DemoMode.keepAlive.append(contentsOf: [store, controller] as [AnyObject])
        UIProbe.reset()
        controller.show(activating: false)
        await pause(0.6)
        guard let window = controller.window, let undo = UndoHooks.latest else { return fail("history", "undo", "no window or no messages") }
        let before = store.history
        guard let entry = before.entries.first(where: { $0.appName == "Mail" }) else { return fail("history", "undo", "no dictation") }
        func file() -> String {
            store.finishWriting()
            return (try? String(contentsOf: folder.appendingPathComponent("History.json"), encoding: .utf8)) ?? ""
        }
        HistoryView.delete(entry, from: store, undo: undo)
        if file().contains(entry.text) { fail("history", "undo", "the deleted dictation is still in the file") }
        await pause(0.5)
        if undo.shown?.hasUndo != true { fail("history", "undo", "no message with Undo") }
        // The message at the bottom center, whole and inside the page.
        if let button = UIProbe.frames["undo.button"]?[""], let text = UIProbe.frames["undo.text"]?[""] {
            // `.global` runs from the window's top edge, title bar included, as window coordinates do from its bottom (#157).
            let height = window.frame.height, width = window.frame.width
            if button.maxY > height - 20 || text.minX < 0 || button.maxX > width { fail("history", "undo", "the message is at \(text) and \(button)") }
            await clickInFront(window, at: NSPoint(x: button.midX, y: height - button.midY))
        } else { fail("history", "undo", "the message is not drawn") }
        await pause(0.3)
        if store.history != before || !file().contains(entry.text) { fail("history", "undo", "Undo did not bring the dictation back as it was") }
        if undo.shown != nil { fail("history", "undo", "the message stayed after Undo") }
        // ⌘Z after Undo brings nothing back a second time.
        window.undoManager?.undo()
        await pause(0.2)
        if store.history != before { fail("history", "undo", "⌘Z undid the same delete again") }
        // ⌘Z, also once the message is gone, and ⇧⌘Z.
        HistoryView.delete(entry, from: store, undo: undo)
        await pause(0.2)
        window.undoManager?.undo()
        await pause(0.2)
        if store.history != before { fail("history", "undo", "⌘Z did not bring the dictation back") }
        window.undoManager?.redo()
        await pause(0.2)
        if store.history.entries.count != before.entries.count - 1 { fail("history", "undo", "⇧⌘Z did not delete it again") }
        window.undoManager?.undo()
        await pause(0.2)
        if store.history != before { fail("history", "undo", "⌘Z did not bring it back the second time") }
        await checkHistoryMenu(window, store: store, undo: undo)
        // "Don't keep" deletes for good, also what could come back until then.
        HistoryView.delete(entry, from: store, undo: undo)
        await pause(0.2)
        settings.historyRetention = .off
        await pause(0.3)
        let kept = store.history
        window.undoManager?.undo()
        await pause(0.2)
        if undo.shown != nil || store.history != kept { fail("history", "undo", "after \"Don't keep\" a dictation came back") }
        settings.historyRetention = .week
        // A closed window forgets its steps.
        if let other = store.history.entries.first { HistoryView.delete(other, from: store, undo: undo) }
        await pause(0.2)
        window.close()
        await pause(0.2)
        let left = store.history
        window.undoManager?.undo()
        await pause(0.2)
        if undo.shown != nil || store.history != left { fail("history", "undo", "a closed window kept its Undo") }
    }

    /// Notes: the file goes to the (check's own) Trash and comes back with its name, date and the last text typed, selected; with
    /// its name taken meanwhile, both stay.
    static func checkNotesUndo(_ main: DemoMode.SampleMain) async {
        guard let window = main.controller.window else { return fail("notes", "undo", "no window") }
        main.model.section = .history
        await pause(0.4)
        main.model.section = .notes
        await pause(1)
        guard let table = views(of: NSTableView.self, in: window.contentView).first, let undo = UndoHooks.latest else {
            return fail("notes", "undo", "no list or no messages")
        }
        func names() -> Set<String> {
            Set((try? FileManager.default.contentsOfDirectory(atPath: main.folder.path))?.filter { $0.hasSuffix(".md") } ?? [])
        }
        func deleteKey(in table: NSTableView) {
            window.makeFirstResponder(table)
            if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                          context: nil, characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: false, keyCode: 51) {
                table.keyDown(with: key)
            }
        }
        await checkNotesMenu(table)
        let all = names()
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        await pause(0.6)
        guard let url = main.notes.detail.shownURL else { return fail("notes", "undo", "no note shown") }
        let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
        // Typed right before the delete, not saved yet.
        main.notes.detail.text += "\nZuletzt getippt"
        deleteKey(in: table)
        await pause(0.8)
        if names() != all.subtracting([url.lastPathComponent]) { fail("notes", "undo", "Delete left \(names().count) of \(all.count) notes") }
        if undo.shown?.hasUndo != true { fail("notes", "undo", "no message with Undo") }
        if window.firstResponder !== table { fail("notes", "undo", "after a delete the list doesn't have the keyboard") }
        undo.undoShown()
        await pause(0.8)
        if names() != all { fail("notes", "undo", "Undo did not bring the note back under its name") }
        // ⌘Z after Undo in the message brings nothing back a second time.
        window.undoManager?.undo()
        await pause(0.6)
        if names() != all { fail("notes", "undo", "⌘Z after Undo changed the notes: \(names().count) of \(all.count)") }
        if (try? String(contentsOf: url, encoding: .utf8))?.contains("Zuletzt getippt") != true { fail("notes", "undo", "the last words typed are gone") }
        // Read from a new URL, which caches nothing; a date set on a file keeps microseconds, not the nanoseconds it had.
        let createdNow = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.creationDateKey]).creationDate
        if let created, let createdNow, abs(createdNow.timeIntervalSince(created)) < 0.001 {} else {
            fail("notes", "undo", "the note has another date: \(String(describing: createdNow)), was \(String(describing: created))")
        }
        if main.notes.detail.shownURL?.lastPathComponent != url.lastPathComponent { fail("notes", "undo", "the note is not shown again") }
        // A note of that name is there meanwhile: both stay.
        deleteKey(in: table)
        await pause(0.8)
        try? "Eine andere Notiz\n".write(to: url, atomically: true, encoding: .utf8)
        window.undoManager?.undo()
        await pause(0.8)
        if names().count != all.count + 1 || (try? String(contentsOf: url, encoding: .utf8)) != "Eine andere Notiz\n" {
            fail("notes", "undo", "a note with the same name was replaced or the deleted one is gone")
        }
        // ⇧⌘Z deletes the note where Undo put it, under its new name, not the other one.
        window.undoManager?.redo()
        await pause(0.8)
        if FileManager.default.fileExists(atPath: VoiceNote.numbered(url, 2).path) || !FileManager.default.fileExists(atPath: url.path) {
            fail("notes", "undo", "⇧⌘Z deleted another note than the one Undo put back")
        }
        // Leaving the page takes its steps: ⌘Z in History brings no note back.
        let left = names()
        main.model.section = .history
        await pause(0.4)
        window.undoManager?.undo()
        await pause(0.6)
        if names() != left { fail("notes", "undo", "⌘Z in History brought back a note") }
        main.model.section = .notes
        await pause(0.6)
        // A note deleted for good from the Trash (or put back in Finder) is not written anew. Asked of the list itself: the page
        // would say so in an alert, which comes onto a display.
        guard let gone = names().sorted().first, let kept = try? Data(contentsOf: main.folder.appendingPathComponent(gone)) else {
            return fail("notes", "undo", "no note to delete")
        }
        let before = names()
        let (trashed, notMoved) = main.notes.moveToTrash([gone])
        if !notMoved.isEmpty || names() != before.subtracting([gone]) { fail("notes", "undo", "\(gone) was not moved to the Trash") }
        try? FileManager.default.removeItem(at: main.trash.appendingPathComponent(gone))
        let (back, failed) = main.notes.putBack(trashed)
        if !back.isEmpty || failed != [gone] || names() != before.subtracting([gone]) {
            fail("notes", "undo", "a note gone from the Trash came back: \(back.map(\.lastPathComponent))")
        }
        try? kept.write(to: main.folder.appendingPathComponent(gone), options: .withoutOverwriting)
        main.notes.reload()
        await pause(0.6)
    }
}
#endif
