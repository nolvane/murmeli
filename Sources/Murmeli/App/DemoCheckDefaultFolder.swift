#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

extension DemoCheck {
    /// Back to the default Murmeli folder (#233): Settings → General offers it only while another folder is in use, asks
    /// with a move's question, which says when the default folder's dictionary is used as it is, changes nothing on
    /// Cancel, moves on Move, is off while a move runs, and is refused like Change… during a meeting, from a folder that
    /// can't be reached and when the folders can't be made (Documents declined). `other` is the folder in use, with a
    /// dictionary and notes; `base` is the check's own folder, standing in for Documents.
    static func checkDefaultFolder(model: MurmeliFolderModel, settings: AppSettings, sync: SettingsSyncer,
                                   store: DictionaryStore, base: URL) async {
        func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        let defaultRoot = base.appendingPathComponent("Documents/Murmeli", isDirectory: true)
        model.defaultRoot = defaultRoot
        let defaultDictionary = MurmeliFolder.Layout(root: defaultRoot).dictionary.appendingPathComponent(DictionaryLocation.fileName)
        try? FileManager.default.createDirectory(at: defaultDictionary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data("Rösti\n".utf8).write(to: defaultDictionary)
        guard let before = settings.murmeliFolder else { return fail("folder", "default", "no folder in use") }
        let usedDictionary = read(store.fileURL)

        UIProbe.reset()
        let controller = HostingWindowController(title: "General", size: NSSize(width: 720, height: 640),
                                                 minimumSize: NSSize(width: 600, height: 400)) {
            SettingsPane { SyncSection(settings: settings, sync: sync, dictionaryStore: store, folders: model) }
        }
        DemoMode.keepAlive.append(controller)
        controller.show(activating: false)
        defer { controller.window?.close() }
        guard let window = controller.window else { return fail("folder", "default", "no window") }
        await pause(0.5)
        // Shown with another folder in use, and enabled (AC1).
        if UIProbe.count("general.useDefault") != 1 || UIProbe.seen["general.useDefault.enabled"] != ["on"] {
            fail("folder", "default", "with another folder: button \(UIProbe.count("general.useDefault")), enabled \(UIProbe.seen["general.useDefault.enabled"]?.sorted() ?? [])")
        }

        /// Clicks the button and returns the question it asked, answered with Move or Cancel without a sheet (D-98).
        func askAndAnswer(move: Bool) async -> String? {
            guard let frame = UIProbe.frames["general.useDefault"]?["button"] else { return nil }
            var asked: String?
            model.answer = { question in
                asked = question
                return move
            }
            defer { model.answer = nil }
            // `.global` runs from the window's top edge, title bar included, as in the settings check.
            await clickInFront(window, at: NSPoint(x: frame.midX, y: window.frame.height - frame.midY))
            _ = await waitUntil { asked != nil }
            return asked
        }

        // The default folder has a dictionary: the question says it is used and yours stays (AC5); Cancel changes nothing (AC3).
        let place = DictionaryPane.displayPath(of: defaultRoot)
        guard let kept = await askAndAnswer(move: false) else { return fail("folder", "default", "the button asked nothing") }
        let keptSentence = String(localized: "That folder already has a dictionary: Murmeli uses it, and yours stays where it is.")
        if !kept.contains(keptSentence) || kept.contains(String(localized: "Your dictionary is copied there."))
            || !kept.contains(place) {
            fail("folder", "default", "with a dictionary there, the question is: \(kept)")
        }
        await pause(0.3)
        if settings.murmeliFolder != before || store.fileURL.path.hasPrefix(defaultRoot.path) {
            fail("folder", "default", "Cancel changed the folder to \(settings.murmeliFolder ?? "none")")
        }

        // Without a dictionary there: the move's own question (AC3), then Move takes the dictionary in use along and puts
        // new notes there (AC4), with the button off while it runs (AC8) and gone after (AC2).
        try? FileManager.default.removeItem(at: defaultDictionary)
        let notes = await model.notesToMove()
        UIProbe.clearSeen()
        guard let copied = await askAndAnswer(move: true) else { return fail("folder", "default", "the button asked nothing the second time") }
        if copied != SyncSection.question(root: defaultRoot, notes: notes) {
            fail("folder", "default", "the question is not a move's: \(copied)")
        }
        _ = await waitUntil(timeout: 5) { settings.murmeliFolder == defaultRoot.path && !model.isMoving }
        let layout = MurmeliFolder.Layout(root: defaultRoot)
        if settings.murmeliFolder != defaultRoot.path || settings.notesFolder != layout.notes.path
            || store.fileURL != defaultDictionary || read(defaultDictionary) != usedDictionary {
            fail("folder", "default", "after Move: folder \(settings.murmeliFolder ?? "none"), dictionary \(store.fileURL.path)")
        }
        if UIProbe.seen["general.useDefault.enabled"]?.contains("off") != true {
            fail("folder", "default", "the button stayed on while the move ran")
        }
        UIProbe.clearSeen()
        await pause(0.4)
        if UIProbe.count("general.useDefault") != 0 { fail("folder", "default", "offered with the default folder in use") }
        if model.offersDefault { fail("folder", "default", "the default folder in use is offered again") }
        // No Murmeli folder yet: not offered either (AC2).
        settings.murmeliFolder = nil
        if model.offersDefault { fail("folder", "default", "offered with no Murmeli folder") }
        settings.murmeliFolder = defaultRoot.path

        // Refused like Change… (AC6, AC7): during a meeting, from a folder that can't be reached, and when the folders
        // can't be made there; the folder in use stays.
        let elsewhere = base.appendingPathComponent("Elsewhere", isDirectory: true)
        guard await model.use(elsewhere) else { return fail("folder", "default", "could not move to another folder: \(model.failure ?? "")") }
        model.isBusy = { true }
        if await model.use(model.defaultRoot) || settings.murmeliFolder != elsewhere.path
            || model.failure != String(localized: "A meeting is being recorded. Move the folder after it.") {
            fail("folder", "default", "during a meeting: \(model.failure ?? "no refusal")")
        }
        model.isBusy = { false }
        let notesThere = settings.notesFolder
        settings.notesFolder = base.appendingPathComponent("Gone").path
        if await model.use(model.defaultRoot) || settings.murmeliFolder != elsewhere.path
            || model.failure != String(localized: "Your dictionary or notes folder can't be reached right now. Move once it is back, so nothing stays behind.") {
            fail("folder", "default", "from a folder that can't be reached: \(model.failure ?? "no refusal")")
        }
        settings.notesFolder = notesThere
        // Documents declined: the default folder's parent can't be made.
        let declined = base.appendingPathComponent("Declined")
        try? Data("not a folder".utf8).write(to: declined)
        model.defaultRoot = declined.appendingPathComponent("Murmeli", isDirectory: true)
        if await model.use(model.defaultRoot) || settings.murmeliFolder != elsewhere.path || !model.documentsDeclined
            || model.failure != String(localized: "Murmeli can't make its folders there. If you declined access to Documents, allow it in System Settings → Privacy & Security → Files and Folders, or choose another folder.") {
            fail("folder", "default", "with Documents declined: \(model.failure ?? "no refusal"), declined \(model.documentsDeclined)")
        }
        model.defaultRoot = MurmeliFolder.defaultRoot
        model.failure = nil
    }
}
#endif
