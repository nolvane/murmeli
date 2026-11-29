import AppKit
import Foundation
import MurmeliKit

/// The dictionary file in `~/Library/Application Support/Murmeli/Dictionary.txt`.
/// Created from a template on first launch and reloaded whenever it changes on disk.
@MainActor
final class DictionaryStore: ObservableObject {
    @Published private(set) var dictionary: UserDictionary = .empty

    let fileURL: URL
    private var watcher: DispatchSourceFileSystemObject?
    private var lastModified: Date?

    init(fileURL: URL = AppInfo.supportDirectory.appendingPathComponent("Dictionary.txt")) {
        self.fileURL = fileURL
        createIfMissing()
        reload()
        watchDirectory()
    }

    func open() {
        createIfMissing()
        NSWorkspace.shared.open(fileURL)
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

    private func edit(_ change: (inout DictionaryFile) throws -> Void) throws {
        createIfMissing()
        defer { reloadNow() }
        // Through a symlink to the file it points to, so a linked (synced) file stays linked.
        let target = fileURL.resolvingSymlinksInPath()
        var file = DictionaryFile(text: try String(contentsOf: target, encoding: .utf8))
        try change(&file)
        // An atomic write would replace a read-only file, so ask first.
        guard FileManager.default.isWritableFile(atPath: target.path) else { throw EditFailure.notWritable }
        try file.text.write(to: target, atomically: true, encoding: .utf8)
    }

    /// Reloads even when the file's date looks unchanged.
    func reloadNow() {
        lastModified = nil
        reload()
    }

    func reload() {
        let modified = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard modified == nil || modified != lastModified else { return }
        lastModified = modified
        let text = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
        let parsed = UserDictionary.parse(text)
        if parsed != dictionary {
            dictionary = parsed
            Log.app.info("Dictionary loaded: \(parsed.terms.count) terms, \(parsed.replacements.count) replacements")
        }
    }

    private func createIfMissing() {
        guard !FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            try UserDictionary.template.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            Log.app.error("Could not create dictionary: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Watches the folder rather than the file, because editors save by replacing the file.
    private func watchDirectory() {
        let directory = fileURL.deletingLastPathComponent()
        let descriptor = Darwin.open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend, .attrib], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.reload()
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }
}
