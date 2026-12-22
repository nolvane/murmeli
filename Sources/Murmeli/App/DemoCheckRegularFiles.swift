#if MURMELI_TOOLS
import AppKit
import MurmeliKit

/// Notes and a chosen folder's dictionary are regular files only (D-154): a link in one's place is neither listed, read, written
/// nor opened, and what it points to stays as it was.
extension DemoCheck {
    static func checkRegularFiles() async {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-files-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let shared = base.appendingPathComponent("Shared", isDirectory: true)
        let outside = base.appendingPathComponent("Outside.txt")
        try? FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        try? "Private line\n".write(to: outside, atomically: true, encoding: .utf8)
        await checkNoteLinks(in: shared, outside: outside)
        await checkDictionaryLinks(base: base, shared: shared, outside: outside)
        if text(outside) != "Private line\n" { fail("files", "outside", "a file behind a link was changed: \(text(outside) ?? "gone")") }
    }

    private static func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    private static func link(_ url: URL, to target: URL) {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
    }

    private static func checkNoteLinks(in folder: URL, outside: URL) async {
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.files"))
        settings.notesFolder = folder.path
        let store = NoteStore(settings: settings)
        var opened: [String] = [], shown: [String] = []
        store.openNote = { opened.append($0.lastPathComponent) }
        store.showInFinder = { shown.append($0.lastPathComponent) }
        let list = NotesList(settings: settings, noteStore: store, open: { opened.append($0.lastPathComponent) }, reveal: { _ in })
        DemoMode.keepAlive.append(contentsOf: [store, list, settings] as [AnyObject])
        func names() -> [String] { if case .notes(let notes) = list.state { notes.map(\.fileName) } else { [] } }
        let note = "2026-12-22 09.00 Plan.md", planted = "2026-12-22 10.00 Call.md"
        let noteURL = folder.appendingPathComponent(note), plantedURL = folder.appendingPathComponent(planted)
        // Only a link: no notes, and "Open last note" shows the folder.
        link(plantedURL, to: outside)
        list.reload()
        _ = await waitUntil(timeout: 3) { list.state == .empty }
        if !names().isEmpty || list.state == .loading { fail("files", "notes", "a link is listed: \(list.state)") }
        store.openLast()
        _ = await waitUntil(timeout: 3) { !opened.isEmpty || !shown.isEmpty }
        if !opened.isEmpty || shown != ["Shared"] { fail("files", "open last note", "opened \(opened), shown \(shown)") }
        // With a real note, that one is listed and opened although the link is newer.
        try? "Plan\n".write(to: noteURL, atomically: true, encoding: .utf8)
        link(plantedURL, to: outside)
        list.reload()
        _ = await waitUntil(timeout: 3) { !names().isEmpty }
        if names() != [note] { fail("files", "notes", "listed \(names())") }
        store.openLast()
        _ = await waitUntil(timeout: 3) { !opened.isEmpty }
        if opened != [note] || shown.count != 1 { fail("files", "open last note", "opened \(opened)") }
        // Shown and typed in, then a link takes its place: never opened, and the text goes into a new note.
        opened = []
        list.detail.show([noteURL])
        _ = await waitUntil(timeout: 3) { list.detail.content == .note }
        store.saved(noteURL)
        guard case .notes(let notes) = list.state, let listed = notes.first else { return fail("files", "notes", "the note is gone") }
        link(noteURL, to: outside)
        list.open(listed)
        store.openLast()
        await pause(0.4)
        if !opened.isEmpty { fail("files", "open", "a link in a note's place was opened: \(opened)") }
        list.detail.text = "Plan\n\nTyped on.\n"
        _ = list.detail.save()
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { PlainFile.isRegular($0) }
        if files.count != 1 || files.first.flatMap(text) != "Plan\n\nTyped on.\n" { fail("files", "save", "\(files.map(\.lastPathComponent)) after typing") }
        // A meeting's file: the write fails, which the meeting tells and Save again answers with a new file.
        let writer = MeetingNoteWriter(folder: folder, createFolder: false)
        do {
            try await writer.update("Meeting\n", at: noteURL)
            fail("files", "meeting", "written through a link")
        } catch {}
        // Delete keeps nothing of what the link points to for Undo.
        list.detail.show([])
        let (trashed, _) = NotesList(settings: settings, noteStore: store, open: { _ in }, reveal: { _ in }, trash: { _ in nil }).moveToTrash([note])
        if trashed.first?.data != nil { fail("files", "delete", "the text behind a link was kept for Undo") }
        for url in [noteURL, plantedURL] + files { try? FileManager.default.removeItem(at: url) }
    }

    private static func checkDictionaryLinks(base: URL, shared: URL, outside: URL) async {
        let own = base.appendingPathComponent("Own/Dictionary.txt"), file = shared.appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(at: own.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "Kubernetes\n".write(to: own, atomically: true, encoding: .utf8)
        try? "Raclette\n".write(to: file, atomically: true, encoding: .utf8)
        let store = DictionaryStore(fileURL: own, folder: shared)
        DemoMode.keepAlive.append(store)
        var opened: [URL] = []
        store.openFile = { opened.append($0) }
        // A copy that is a link is not offered, and one exchanged after it was offered is not merged.
        let copy = shared.appendingPathComponent("Dictionary 2.txt")
        link(copy, to: outside)
        store.reloadNow()
        if !store.copies.isEmpty { fail("files", "copy", "a link is offered as a copy") }
        try? FileManager.default.removeItem(at: copy)
        try? "Fondue\n".write(to: copy, atomically: true, encoding: .utf8)
        store.reloadNow()
        if store.copies.count != 1 { fail("files", "copy", "a real copy is not offered") }
        link(copy, to: outside)
        if (try? await store.mergeCopy("Dictionary 2.txt")) != nil { fail("files", "copy", "a link was merged") }
        if text(file) != "Raclette\n" { fail("files", "copy", "the dictionary holds \(text(file) ?? "nothing")") }
        try? FileManager.default.removeItem(at: copy)
        // The dictionary itself: the words stay, nothing can be changed, opened or taken along, and the page says why.
        link(file, to: outside)
        store.reloadNow()
        if !store.isLinked || store.isEditable || store.dictionary.terms != ["Raclette"] {
            fail("files", "dictionary", "linked \(store.isLinked), editable \(store.isEditable), words \(store.dictionary.terms)")
        }
        if (try? store.add(.term("Fondue"))) != nil { fail("files", "dictionary", "a word was added through a link") }
        store.open()
        if !opened.isEmpty { fail("files", "dictionary", "a link was opened") }
        if (try? await store.export(to: base.appendingPathComponent("Export.txt"))) != nil { fail("files", "dictionary", "exported through a link") }
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.files"))
        let stats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.files"))
        let controller = HostingWindowController(title: "Dictionary", size: NSSize(width: 720, height: 520),
                                                 minimumSize: NSSize(width: 540, height: 360)) {
            DictionaryPane(settings: settings, dictionaryStore: store, corrections: .throwaway(dictionaryStore: store), stats: stats)
        }
        DemoMode.keepAlive.append(contentsOf: [settings, stats, controller] as [AnyObject])
        let before = UIProbe.count("dictionary.linked")
        controller.show(activating: false)
        _ = await waitUntil(timeout: 3) { UIProbe.count("dictionary.linked") > before }
        if UIProbe.count("dictionary.linked") <= before { fail("files", "dictionary", "the page doesn't say that the file is a link") }
        controller.window?.close()
        // Started with the link there: this Mac's own words, not told as read from there, and a move says why it can't.
        let fresh = DictionaryStore(fileURL: own, folder: shared)
        settings.dictionaryFolder = shared.path
        let folders = MurmeliFolderModel(settings: settings, dictionaryStore: fresh)
        DemoMode.keepAlive.append(contentsOf: [fresh, folders] as [AnyObject])
        if !fresh.isLinked || fresh.hasReadFileInUse || fresh.dictionary.terms != ["Kubernetes"] {
            fail("files", "start", "linked \(fresh.isLinked), words \(fresh.dictionary.terms)")
        }
        let moved = await folders.use(base.appendingPathComponent("Murmeli", isDirectory: true))
        if moved || folders.failure != DictionaryPane.message(for: DictionaryLocation.Failure.linked) { fail("files", "start", "moved \(moved), said \(folders.failure ?? "nothing")") }
        // The file itself again: used at the next look, opened and editable.
        try? FileManager.default.removeItem(at: file)
        try? "Raclette\nZüri\n".write(to: file, atomically: true, encoding: .utf8)
        store.reload()
        if store.isLinked || !store.isEditable || store.dictionary.terms.count != 2 { fail("files", "dictionary", "the file itself is not used again") }
        store.open()
        if opened != [file] { fail("files", "dictionary", "the file itself is not opened") }
        // Going back while a link stands there keeps this Mac's own dictionary.
        link(file, to: outside)
        store.reloadNow()
        if (try? store.useDefaultFolder()) != nil || text(own) != "Kubernetes\n" { fail("files", "dictionary", "back with \(text(own) ?? "nothing")") }
        try? FileManager.default.removeItem(at: file)
    }
}
#endif
