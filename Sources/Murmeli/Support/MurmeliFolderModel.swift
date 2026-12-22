import AppKit
import Foundation
import MurmeliKit

/// The Murmeli folder (#200, D-107): one folder with `Dictionary`, `Notes` and `Settings`, chosen in Settings → General.
/// Nothing moves on its own: an installation from before keeps its folders until you click "Move into the Murmeli
/// folder…" (owner's decision). The dictionary is copied in (D-25's rule: a folder that already has one uses it as it
/// is), the notes and this Mac's sync file are moved, and what could not be moved stays where it was and is named.
@MainActor
final class MurmeliFolderModel: ObservableObject {
    /// What a move did, shown under the folder.
    struct Report: Equatable {
        var notesMoved = 0
        var notMoved: [String] = []
        /// The folder already had a dictionary (another Mac's), which is used as it is.
        var usedExistingDictionary = false
    }

    @Published private(set) var isMoving = false
    @Published var report: Report?
    @Published var failure: String?
    /// Access to Documents was declined when the folders were made there (AC9): General says so with a way to
    /// System Settings.
    @Published private(set) var documentsDeclined = false

    private let settings: AppSettings
    private let dictionaryStore: DictionaryStore
    weak var syncer: SettingsSyncer?
    /// Where an installation from before keeps its notes without a chosen folder.
    var notesDefaultFolder: URL = NoteStore.documentsFolder
    /// The default Murmeli folder, `Documents/Murmeli`; `demo check` uses a stand-in, so it never touches Documents.
    var defaultRoot: URL = MurmeliFolder.defaultRoot
    /// A running meeting writes into the notes folder: nothing moves meanwhile (#112).
    var isBusy: () -> Bool = { false }
    /// The note being typed in is saved and let go before its file moves (#199); false keeps everything as it is.
    var beforeMove: () -> Bool = { true }
    /// Answers the question before a move without showing it, true for Move: only `demo check` sets it, whose windows
    /// must never reach a display, where a sheet would bring them (D-98).
    var answer: ((String) -> Bool)?
    /// Moves originals across disks to the Trash; `demo check` replaces it.
    var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    init(settings: AppSettings, dictionaryStore: DictionaryStore) {
        self.settings = settings
        self.dictionaryStore = dictionaryStore
    }

    /// The Murmeli folder in use; nil until one is chosen or moved into.
    var root: URL? { settings.murmeliFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } }
    var isReachable: Bool { root.map { FileManager.default.fileExists(atPath: $0.path) } ?? true }
    /// Where the notes are now.
    var notesFolder: URL { settings.notesFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? notesDefaultFolder }
    /// Where the dictionary is now.
    var dictionaryFolder: URL { dictionaryStore.fileURL.deletingLastPathComponent() }

    /// Where "Move into the Murmeli folder…" goes: a shared dictionary folder from before stays the shared place, so
    /// the Macs that share it keep doing so; else `Documents/Murmeli`.
    var proposedRoot: URL {
        settings.dictionaryFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultRoot
    }

    /// Another Murmeli folder than the default one is in use, so General offers to go back to the default (#233).
    var offersDefault: Bool { root.map { !MurmeliFolder.sameFolder($0, defaultRoot) } ?? false }

    /// `root` already has a dictionary, which a move uses as it is (D-25's rule), read off the main thread (D-31).
    func hasDictionary(in root: URL) async -> Bool {
        let file = MurmeliFolder.Layout(root: root).dictionary.appendingPathComponent(DictionaryLocation.fileName)
        return await Task.detached { FileManager.default.fileExists(atPath: file.path) }.value
    }

    /// A folder too broad to be the Murmeli folder: its own `Notes` would hold the user's other files.
    static func isTooBroad(_ root: URL) -> Bool {
        let manager = FileManager.default
        let broad = [manager.homeDirectoryForCurrentUser, URL(fileURLWithPath: "/")]
            + [.documentDirectory, .desktopDirectory, .downloadsDirectory].compactMap {
                manager.urls(for: $0, in: .userDomainMask).first
            }
        return broad.contains { MurmeliFolder.sameFolder($0, root) }
            || root.standardizedFileURL.pathComponents.count <= 2
    }

    /// How many notes a move takes along, read off the main thread.
    func notesToMove() async -> Int {
        let folder = notesFolder
        return await Task.detached {
            MurmeliFolder.notes(in: folder).count
        }.value
    }

    /// Uses `root` as the Murmeli folder, taking the dictionary, the notes and this Mac's sync file along. False, with
    /// `failure` set, when nothing changed: the folders couldn't be made (Documents declined, no access) or the
    /// dictionary couldn't be put there; the old places stay in use then.
    /// `moving: false` (the setup assistant) makes the folders and uses them without taking any note or sync file
    /// along: nothing moves without a click (owner's decision).
    @discardableResult
    func use(_ root: URL, moving: Bool = true) async -> Bool {
        guard !isMoving else { return false }
        if isBusy() {
            failure = String(localized: "A meeting is being recorded. Move the folder after it.")
            return false
        }
        if Self.isTooBroad(root) {
            failure = String(localized: "Choose or make a folder of its own for Murmeli, not your home, Documents or Desktop folder.")
            return false
        }
        // A link in the dictionary's place takes nothing along (D-154), and says so instead of "can't be reached".
        if dictionaryStore.isLinked {
            failure = DictionaryPane.message(for: DictionaryLocation.Failure.linked)
            return false
        }
        // What moves must be there: a dictionary folder that can't be reached would leave its words behind and a
        // template in use, notes in a folder that is gone would be reported as none (AC5).
        if !dictionaryStore.isReachable || !dictionaryStore.hasReadFileInUse
            || settings.notesFolder != nil && !FileManager.default.fileExists(atPath: notesFolder.path) {
            failure = String(localized: "Your dictionary or notes folder can't be reached right now. Move once it is back, so nothing stays behind.")
            return false
        }
        if moving, !beforeMove() { return false }
        isMoving = true
        defer { isMoving = false }
        report = nil
        failure = nil
        let oldNotes = notesFolder
        let oldSync = syncer?.folder
        let device = settings.syncDevice
        let trash = trash
        // The folders first, off the main thread: in Documents, macOS asks for access here (owner's decision).
        let layout: MurmeliFolder.Layout
        do {
            layout = try await Task.detached { try MurmeliFolder.create(root) }.value
        } catch {
            documentsDeclined = MurmeliFolder.sameFolder(root.deletingLastPathComponent(), defaultRoot.deletingLastPathComponent())
            failure = String(localized: "Murmeli can't make its folders there. If you declined access to Documents, allow it in System Settings → Privacy & Security → Files and Folders, or choose another folder.")
            return false
        }
        // The dictionary: on failure nothing changes and it keeps working from where it is (AC5).
        let adoption: DictionaryLocation.Adoption?
        do {
            adoption = try dictionaryStore.choose(layout.dictionary, settings: settings)
        } catch {
            failure = DictionaryPane.message(for: error)
            return false
        }
        documentsDeclined = false
        settings.notesFolder = layout.notes.path
        settings.murmeliFolder = root.path
        var result = Report(usedExistingDictionary: adoption == .usedExisting)
        guard moving else {
            syncer?.readFolder()
            return true
        }
        let moved = await Task.detached { () -> (MurmeliFolder.Moved, String?) in
            let notes = MurmeliFolder.moveNotes(from: oldNotes, to: layout.notes, trash: trash)
            // This Mac's sync file, never over one already there (another copy of its own).
            var syncFailed: String?
            if let oldSync, !MurmeliFolder.sameFolder(oldSync, layout.settings) {
                let name = SettingsSync.fileName(device: device)
                let file = oldSync.appendingPathComponent(name)
                let target = layout.settings.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: file.path), !FileManager.default.fileExists(atPath: target.path) {
                    do { _ = try MurmeliFolder.move(file, into: layout.settings, trash: trash) } catch { syncFailed = name }
                }
            }
            return (notes, syncFailed)
        }.value
        result.notesMoved = moved.0.count
        result.notMoved = moved.0.failed + (moved.1.map { [$0] } ?? [])
        report = result
        Log.app.notice("Murmeli folder in use: \(result.notesMoved) notes moved, \(result.notMoved.count) not moved")
        syncer?.readFolder()
        return true
    }
}
