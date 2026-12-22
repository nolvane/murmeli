import AppKit
import Combine
import Foundation
import MurmeliKit

/// Where voice notes go (#85, D-42): `Documents/Murmeli Notes`, or a folder you chose. Each note is a new `.md`
/// file holding only its text; an existing file is never overwritten or changed.
@MainActor
final class NoteStore: ObservableObject {
    /// The note saved last in this run, for "Open last note" without listing the folder.
    @Published private(set) var lastNote: URL?
    /// A file in the folder was written by something else than a save here: a meeting's transcript, made and growing
    /// while it records (#240, AC9).
    let changes = PassthroughSubject<URL, Never>()

    /// Opens a note in its app and shows the folder in Finder; replaced in `demo check`. The folder is shown whatever stands
    /// there: "opening" one would start it when it is an app (D-154).
    var openNote: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var showInFinder: (URL) -> Void = { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: $0.path) }

    private let settings: AppSettings
    private let defaultFolder: URL

    init(settings: AppSettings, defaultFolder: URL = NoteStore.documentsFolder) {
        self.settings = settings
        self.defaultFolder = defaultFolder
    }

    nonisolated static var documentsFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Murmeli Notes", isDirectory: true)
    }

    var folder: URL {
        settings.notesFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultFolder
    }

    var usesDefaultFolder: Bool { settings.notesFolder == nil }

    enum SaveError: Error {
        case folderMissing
        case notWritten
    }

    /// Saves a note off the main thread (D-31) and returns its file. Creates the default folder when it is
    /// missing; a chosen folder that is gone is an error, so a note never lands somewhere unexpected.
    func save(_ text: String, title: String, date: Date) async throws -> URL {
        let folder = folder
        let createFolder = usesDefaultFolder
        let url = try await Task.detached { () throws -> URL in
            try Self.write(VoiceNote.content(text), title: title, date: date, to: folder, createFolder: createFolder)
        }.value
        lastNote = url
        return url
    }

    /// A note written in the main window was saved (#147), so the list shows it.
    func saved(_ url: URL) {
        lastNote = url
    }

    /// A meeting wrote its file (#240): the lists read the folder again.
    func changed(_ url: URL) {
        changes.send(url)
    }

    /// The default folder is made when the note shortcut is turned on, so macOS asks for access to Documents
    /// then, in Settings, and not in the middle of a note.
    func prepareFolder() {
        guard usesDefaultFolder else { return }
        let folder = folder
        Task.detached { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    }

    /// Writes and removes a small file in a folder you just chose, so macOS asks for access now (Desktop,
    /// Downloads, a drive) and not during a note. False when it can't be written.
    nonisolated static func tryWriting(in folder: URL) -> Bool {
        let probe = folder.appendingPathComponent(".murmeli-\(UUID().uuidString)")
        guard (try? Data().write(to: probe, options: [.withoutOverwriting])) != nil else { return false }
        try? FileManager.default.removeItem(at: probe)
        return true
    }

    func showFolder() {
        let folder = folder
        Task.detached {
            if Self.isUsableDefault(folder) { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            await MainActor.run { self.showInFinder(folder) }
        }
    }

    /// The note saved last; after a restart the newest one in the folder, listed off the main thread.
    func openLast() {
        if let lastNote, PlainFile.isRegular(lastNote) {
            openNote(lastNote)
            return
        }
        let folder = folder
        Task.detached {
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
            let files = urls.filter { VoiceNote.isListed($0.lastPathComponent) && PlainFile.isRegular($0) }.map { url in
                (name: url.lastPathComponent,
                 created: (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
            }
            let url = VoiceNote.newest(files).map { folder.appendingPathComponent($0) }
            await MainActor.run {
                if let url, PlainFile.isRegular(url) { self.openNote(url) } else { self.showInFinder(folder) }
            }
        }
    }

    private nonisolated static func isUsableDefault(_ folder: URL) -> Bool {
        folder == documentsFolder
    }

    /// Creates the file inside a coordinated write, never replacing one: a taken name gets ` 2`, ` 3` …
    nonisolated static func write(_ content: String, title: String, date: Date, to folder: URL,
                                  createFolder: Bool) throws -> URL {
        var isFolder: ObjCBool = false
        if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) || !isFolder.boolValue {
            guard createFolder else { throw SaveError.folderMissing }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let data = Data(content.utf8)
        for number in 1...200 {
            let url = folder.appendingPathComponent(VoiceNote.fileName(date: date, title: title, number: number))
            var coordinationError: NSError?
            var result: Result<Bool, Error> = .success(false)
            NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { target in
                do {
                    try data.write(to: target, options: [.withoutOverwriting])
                    result = .success(true)
                } catch let error as CocoaError where error.code == .fileWriteFileExists {
                    result = .success(false)
                } catch {
                    result = .failure(error)
                }
            }
            if let coordinationError { throw coordinationError }
            if try result.get() { return url }
        }
        throw SaveError.notWritten
    }
}
