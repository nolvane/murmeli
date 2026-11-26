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
