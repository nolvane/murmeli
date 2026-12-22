import AppKit
import Combine
import Foundation
import MurmeliKit

/// The dictionary file, `~/Library/Application Support/Murmeli/Dictionary.txt` or `Dictionary.txt` in a
/// folder you chose (D-25). Created from a template on first launch and reloaded whenever it changes on disk.
@MainActor
final class DictionaryStore: ObservableObject {
    @Published private(set) var dictionary: UserDictionary = .empty
    /// The file in use.
    @Published private(set) var fileURL: URL
    /// False while a chosen folder can't be reached; the last loaded dictionary stays in use meanwhile.
    @Published private(set) var isReachable = true
    /// The file can't be written (#198, AC14): adding, editing, deleting and importing are off meanwhile.
    @Published private(set) var isReadOnly = false
    /// The file is there but can't be read (another encoding, no permission): the dictionary loaded last stays in use, and
    /// every reload tries again (#280, D-142).
    @Published private(set) var isUnreadable = false
    /// It can't be read because a link stands in its place in a chosen folder (D-154).
    @Published private(set) var isLinked = false
    /// Whether entries can be changed now.
    var isEditable: Bool { isReachable && !isReadOnly && !isUnreadable }
    /// Copies of the dictionary a sync tool kept next to it when two Macs changed it while apart (#121, AC15).
    @Published private(set) var copies: [String] = []
    /// Every change seen in the folder, for settings sync (#121), whether or not the dictionary changed.
    let folderEvents = PassthroughSubject<Void, Never>()

    /// The file in Murmeli's own folder.
    let defaultFileURL: URL
    var usesCustomFolder: Bool { fileURL != defaultFileURL }

    /// Called after the file in use was really read (not while its folder can't be reached, not after a failed
    /// read), so the dictionary's counters are pruned only against a dictionary that is there (#109).
    var onLoaded: ((UserDictionary) -> Void)?
    /// The file the loaded dictionary was really read from; nil after a failed read or before the first one.
    private var readFrom: URL?
    /// Whether the dictionary in use was read from the file in use (not a fallback kept while a folder is gone).
    var hasReadFileInUse: Bool { readFrom == fileURL }

    /// Opens the file in its app; replaced in `demo check`.
    var openFile: (URL) -> Void = { NSWorkspace.shared.open($0) }

    private var watchers: [DispatchSourceFileSystemObject] = []
    private var lastModified: Date?

    init(fileURL: URL = AppInfo.supportDirectory.appendingPathComponent(DictionaryLocation.fileName),
         folder: URL? = nil) {
        defaultFileURL = fileURL
        self.fileURL = fileURL
        if folder == nil { createIfMissing() }
        // The local file first: with a chosen folder it is the fallback while that folder can't be reached.
        reload()
        if let folder {
            relocate(to: DictionaryLocation.fileURL(folder: folder, defaultFile: fileURL))
        } else {
            watch()
        }
    }

    /// Uses `Dictionary.txt` in the chosen folder: its own when it has one, else a copy of the current one.
    func chooseFolder(_ folder: URL) throws -> DictionaryLocation.Adoption {
        let result = try DictionaryLocation.adopt(folder: folder, current: fileURL, defaultFile: defaultFileURL)
        relocate(to: DictionaryLocation.fileURL(folder: folder, defaultFile: defaultFileURL))
        return result
    }

    /// Whether `folder` is Murmeli's own folder.
    func isDefaultFolder(_ folder: URL) -> Bool {
        folder.standardizedFileURL.resolvingSymlinksInPath()
            == defaultFileURL.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
    }

    /// Choosing a folder, from Settings or a test session (#96): Murmeli's own folder goes back to it (`nil`),
    /// any other is adopted (D-25) and kept in the settings. Throws as `chooseFolder` and `useDefaultFolder` do.
    @discardableResult
    func choose(_ folder: URL, settings: AppSettings) throws -> DictionaryLocation.Adoption? {
        if isDefaultFolder(folder) {
            defer { settings.dictionaryFolder = nil }
            try useDefaultFolder()
            return nil
        }
        let adoption = try chooseFolder(folder)
        settings.dictionaryFolder = folder.path
        return adoption
    }

    /// Goes back to Murmeli's own folder, taking the shared dictionary along. Throws when the shared one
    /// could not be copied back; the switch happens anyway, with this Mac's dictionary as it was.
    func useDefaultFolder() throws {
        defer { relocate(to: defaultFileURL) }
        guard usesCustomFolder else { return }
        guard !isLinked else { throw DictionaryLocation.Failure.linked }
        guard isReachable else { throw DictionaryLocation.Failure.unreachable }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try DictionaryLocation.copyBack(from: fileURL, to: defaultFileURL)
    }

    private func relocate(to url: URL) {
        watchers.forEach { $0.cancel() }
        watchers = []
        fileURL = url
        createIfMissing()
        reloadNow()
        watch()
    }

    func open() {
        createIfMissing()
        // macOS opens a link as what it points to, an app included, so in a chosen folder only the file itself is opened.
        guard !usesCustomFolder || PlainFile.isRegular(fileURL) else { return reloadNow() }
        openFile(fileURL)
    }

    func revealInFinder() {
        createIfMissing()
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    enum EditFailure: Error {
        /// The file is read-only.
        case notWritable
    }

    /// Adds, changes or removes one entry of the file (D-18). The file is read right before, so
    /// changes made meanwhile in a text editor stay, and reloaded right after, also when it failed.
    func add(_ entry: DictionaryEntry) throws {
        try edit { try $0.add(entry) }
    }

    func replace(_ old: DictionaryEntry, with new: DictionaryEntry) throws {
        try edit { try $0.replace(old, with: new) }
    }

    func remove(_ entry: DictionaryEntry) throws {
        try edit { try $0.remove(entry) }
    }

    /// Removes several entries in one write and returns what puts them back (#198, D-105).
    func remove(_ entries: [DictionaryEntry]) throws -> DictionaryFile.Removal {
        var removal: DictionaryFile.Removal?
        try edit { removal = try $0.remove(entries) }
        guard let removal else { throw DictionaryFile.EditError.notFound }
        return removal
    }

    /// Puts removed entries back where they were, skipping any that is there again; returns how many came back.
    @discardableResult
    func restore(_ removal: DictionaryFile.Removal) throws -> Int {
        var restored = 0
        try edit { restored = $0.restore(removal) }
        return restored
    }

    /// Turns a vocabulary pack on or off with its one line in the file (#110, D-68), as any edit.
    func addPack(_ id: String) throws {
        try edit { $0.addPack(id) }
    }

    func removePack(_ id: String) throws {
        try edit { $0.removePack(id) }
    }

    private func edit(_ change: (inout DictionaryFile) throws -> Void) throws {
        createIfMissing()
        defer { reloadNow() }
        try Self.apply(to: fileURL, defaultFile: defaultFileURL) { file -> Bool in
            try change(&file)
            return true
        }
    }

    enum ImportFailure: Error {
        /// The chosen file can't be read as text.
        case notText
        /// The chosen file holds no word, replacement or snippet.
        case noEntries
    }

    /// What an import would add, worked out on a copy without writing (#110, D-57), so you confirm it first.
    struct ImportPreview: Sendable {
        let text: String
        let result: DictionaryFile.ImportResult
    }

    /// Reads the chosen file and merges it into a copy of the dictionary, off the main thread (D-31).
    func previewImport(from source: URL) async throws -> ImportPreview {
        try await preview { try Self.importText(from: source) }
    }

    private func preview(_ source: @escaping @Sendable () throws -> String) async throws -> ImportPreview {
        createIfMissing()
        let fileURL = fileURL, defaultFile = defaultFileURL
        return try await Task.detached {
            let text = try source()
            var file = DictionaryFile(text: try Self.text(of: fileURL, defaultFile: defaultFile))
            let result = file.add(contentsOf: text)
            if result.isEmpty { throw ImportFailure.noEntries }
            return ImportPreview(text: text, result: result)
        }.value
    }

    /// Adds the previewed entries in one edit, off the main thread (D-31): the file is read again right before, with
    /// the same checks and one write as any edit (D-18), and nothing is written when nothing is added.
    func importEntries(_ preview: ImportPreview) async throws -> DictionaryFile.ImportResult {
        createIfMissing()
        defer { reloadNow() }
        let fileURL = fileURL, defaultFile = defaultFileURL
        let text = preview.text
        return try await Task.detached {
            var result = DictionaryFile.ImportResult(added: 0, duplicates: 0, invalid: 0)
            try Self.apply(to: fileURL, defaultFile: defaultFile) { file -> Bool in
                result = file.add(contentsOf: text)
                return result.added > 0 || result.packs > 0
            }
            return result
        }.value
    }

    /// The text of a file picked for import: UTF-8, else an encoding the file names (UTF-16 with its mark).
    nonisolated private static func importText(from source: URL) throws -> String {
        let text: String
        if let utf8 = try? String(contentsOf: source, encoding: .utf8) {
            text = utf8
        } else {
            var encoding = String.Encoding.utf8
            guard let detected = try? String(contentsOf: source, usedEncoding: &encoding) else {
                throw ImportFailure.notText
            }
            text = detected
        }
        guard !text.contains("\0") else { throw ImportFailure.notText }
        return text
    }

    /// Merges a copy a sync tool kept (#121, AC15): its words, replacements and snippets that the dictionary doesn't
    /// have are added, as an import adds them, then the copy goes to the Trash. A word removed on one Mac can come
    /// back this way, which is why it is your click and not automatic. Returns how many entries were added.
    func mergeCopy(_ name: String) async throws -> Int {
        guard copies.contains(name) else { return 0 }
        let copy = fileURL.deletingLastPathComponent().appendingPathComponent(name)
        var added = 0
        do {
            // Only a regular file: a link would bring another file's lines into a dictionary others read (D-154).
            let preview = try await preview {
                guard let text = try? PlainFile.text(of: copy), !text.contains("\0") else { throw ImportFailure.notText }
                return text
            }
            added = try await importEntries(preview).added
        } catch ImportFailure.noEntries {
            // Nothing new in it: only the copy goes.
        }
        try await Task.detached {
            var coordinationError: NSError?
            var trashError: Error?
            NSFileCoordinator().coordinate(writingItemAt: copy, options: .forDeleting, error: &coordinationError) { url in
                do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) } catch { trashError = error }
            }
            if let error = coordinationError ?? trashError { throw error }
        }.value
        reloadNow()
        Log.app.info("Dictionary copy merged: \(added) entries added")
        return added
    }

    func revealCopy(_ name: String) {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL.deletingLastPathComponent().appendingPathComponent(name)])
    }

    /// Writes the file in use as it is, comments and order included, to `destination` (#110, D-57).
    func export(to destination: URL) async throws {
        createIfMissing()
        let fileURL = fileURL, defaultFile = defaultFileURL
        try await Task.detached {
            let text = try Self.text(of: fileURL, defaultFile: defaultFile)
            try text.write(to: destination, atomically: true, encoding: .utf8)
        }.value
    }

    /// Reads the file, changes it, and writes it back when `change` says it changed something. The file is read
    /// right before, so changes made meanwhile in a text editor stay.
    nonisolated private static func apply(to fileURL: URL, defaultFile: URL, _ change: (inout DictionaryFile) throws -> Bool) throws {
        var file = DictionaryFile(text: try text(of: fileURL, defaultFile: defaultFile))
        guard try change(&file) else { return }
        // An atomic write would replace a read-only file, so ask first.
        guard FileManager.default.isWritableFile(atPath: fileURL.resolvingSymlinksInPath().path) else {
            throw EditFailure.notWritable
        }
        // In Murmeli's own folder through a symlink to the file it points to, so a linked (synced) file stays linked.
        try DictionaryLocation.write(file.text, to: fileURL, followsLink: fileURL == defaultFile)
    }

    /// The text of the file in use, or why it can't be read now.
    nonisolated private static func text(of fileURL: URL, defaultFile: URL) throws -> String {
        guard !DictionaryLocation.isRefusedLink(fileURL, defaultFile: defaultFile) else { throw DictionaryLocation.Failure.linked }
        guard DictionaryLocation.isReachable(fileURL) else { throw DictionaryLocation.Failure.unreachable }
        if DictionaryLocation.startDownloadIfNeeded(fileURL) { throw DictionaryLocation.Failure.notDownloaded }
        return try DictionaryLocation.read(fileURL, followsLink: fileURL == defaultFile)
    }

    /// Reloads even when the file's date looks unchanged.
    func reloadNow() {
        lastModified = nil
        reload()
    }

    func reload() {
        let linked = DictionaryLocation.isRefusedLink(fileURL, defaultFile: defaultFileURL)
        if linked != isLinked {
            isLinked = linked
            // What stands there now is read below, or once iCloud has loaded it.
            if !linked { isUnreadable = false }
        }
        // Behind a link the folder is there: the file in it is what can't be used.
        let reachable = linked || DictionaryLocation.isReachable(fileURL)
        if reachable != isReachable {
            isReachable = reachable
            // A folder that comes back (iCloud Drive on again, a drive plugged in) is watched again.
            if reachable {
                createIfMissing()
                watch()
            }
        }
        // Gone: keep the dictionary loaded last.
        guard reachable else { return }
        let folder = fileURL.deletingLastPathComponent()
        let found = usesCustomFolder
            ? SettingsSync.dictionaryCopies(in: (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [],
                                            dictionary: fileURL.lastPathComponent)
                .filter { PlainFile.isRegular(folder.appendingPathComponent($0)) }
            : []
        if found != copies { copies = found }
        folderEvents.send()
        guard !linked else {
            if !isUnreadable { isUnreadable = true }
            lastModified = nil
            Log.app.error("A link stands in the dictionary's place in the chosen folder, keeping the words loaded last")
            return
        }
        // Not downloaded from iCloud yet: reading would wait for it, so load it on a later reload.
        if DictionaryLocation.startDownloadIfNeeded(fileURL) {
            lastModified = nil
            return
        }
        // Before the date check: changing the file's permissions leaves its date as it was.
        let readOnly = FileManager.default.fileExists(atPath: fileURL.path)
            && !FileManager.default.isWritableFile(atPath: fileURL.resolvingSymlinksInPath().path)
        if readOnly != isReadOnly { isReadOnly = readOnly }
        let modified = DictionaryLocation.modificationDate(of: fileURL)
        guard modified == nil || modified != lastModified else { return }
        lastModified = modified
        let text = try? DictionaryLocation.read(fileURL, followsLink: !usesCustomFolder)
        let unreadable = text == nil && FileManager.default.fileExists(atPath: fileURL.path)
        if unreadable != isUnreadable { isUnreadable = unreadable }
        guard !unreadable else {
            lastModified = nil
            Log.app.error("Dictionary file can't be read, keeping the words loaded last")
            return
        }
        // Before the dictionary: whoever follows it asks `hasReadFileInUse`.
        readFrom = text == nil ? nil : fileURL
        let parsed = UserDictionary.parse(text ?? "")
        if parsed != dictionary {
            dictionary = parsed
            Log.app.info("Dictionary loaded: \(parsed.terms.count) terms, \(parsed.replacements.count) replacements")
        }
        if text != nil { onLoaded?(parsed) }
    }

    /// Writes the template only into a folder that is there, never creating the folder.
    private func createIfMissing() {
        guard !DictionaryLocation.isRefusedLink(fileURL, defaultFile: defaultFileURL),
              DictionaryLocation.isReachable(fileURL), !FileManager.default.fileExists(atPath: fileURL.path)
        else { return }
        do {
            try DictionaryLocation.write(UserDictionary.template, to: fileURL, followsLink: !usesCustomFolder)
        } catch {
            Log.app.error("Could not create dictionary: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Watches the folder rather than the file, because editors save by replacing the file; for a linked
    /// file also the folder of the file it points to.
    private func watch() {
        watchers.forEach { $0.cancel() }
        let folders = [fileURL.deletingLastPathComponent()]
            + (usesCustomFolder ? [] : [fileURL.resolvingSymlinksInPath().deletingLastPathComponent()])
        watchers = folders.reduce(into: [URL]()) { if !$0.contains($1) { $0.append($1) } }.compactMap(watcher(for:))
    }

    private func watcher(for directory: URL) -> DispatchSourceFileSystemObject? {
        let descriptor = Darwin.open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend, .attrib], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.reload()
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }
}
