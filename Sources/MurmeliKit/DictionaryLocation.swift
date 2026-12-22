import Foundation

/// Where the dictionary file is: Murmeli's own folder, or a folder you choose, for example in iCloud Drive
/// to share it between Macs (D-25). Only the dictionary moves; the speech models and the history stay.
public enum DictionaryLocation {
    public static let fileName = "Dictionary.txt"

    public enum Failure: Error, Equatable {
        /// The folder is gone: deleted, iCloud Drive turned off or a drive disconnected.
        case unreachable
        /// iCloud has not downloaded the file yet; reading it now would wait for the download.
        case notDownloaded
        /// The dictionary in a chosen folder is a link to another file, which is never followed there (D-154).
        case linked
    }

    public enum Adoption: Equatable {
        /// The folder had no dictionary, so this Mac's was copied there.
        case copied
        /// The folder's own dictionary is used as it is.
        case usedExisting
    }

    /// The dictionary file for a chosen folder, or the default file without one.
    public static func fileURL(folder: URL?, defaultFile: URL) -> URL {
        folder.map { $0.appendingPathComponent(fileName) } ?? defaultFile
    }

    /// Whether a link stands where the dictionary of a chosen folder belongs. Others may write into that folder, so a link
    /// there is neither read, written nor opened (D-154); the one in Murmeli's own folder is yours and is followed (D-18).
    public static func isRefusedLink(_ file: URL, defaultFile: URL) -> Bool {
        file != defaultFile && PlainFile.isLink(file)
    }

    /// Whether the folder holding the file is there. A missing folder is never created.
    public static func isReachable(_ file: URL, fileManager: FileManager = .default) -> Bool {
        var isDirectory: ObjCBool = false
        let folder = file.resolvingSymlinksInPath().deletingLastPathComponent()
        return fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Switches to a chosen folder: its own dictionary counts when it has one, and this Mac's file stays
    /// untouched either way; an empty folder gets a copy of this Mac's dictionary.
    @discardableResult
    public static func adopt(folder: URL, current: URL, defaultFile: URL? = nil, fileManager: FileManager = .default) throws -> Adoption {
        // Without one, `current` is Murmeli's own file.
        let defaultFile = defaultFile ?? current
        let target = fileURL(folder: folder, defaultFile: defaultFile)
        guard !isRefusedLink(target, defaultFile: defaultFile), !isRefusedLink(current, defaultFile: defaultFile) else { throw Failure.linked }
        guard isReachable(target, fileManager: fileManager) else { throw Failure.unreachable }
        if fileManager.fileExists(atPath: target.path) { return .usedExisting }
        // A missing local file leaves the folder empty; the store then writes the template there.
        guard fileManager.fileExists(atPath: current.path) else { return .copied }
        if startDownloadIfNeeded(current, fileManager: fileManager) { throw Failure.notDownloaded }
        try write(try read(current, followsLink: current == defaultFile), to: target, followsLink: false)
        return .copied
    }

    /// Switches back to the default folder, keeping what was added while sharing: the shared text replaces
    /// the local one. An unreadable shared file throws and leaves the local file alone.
    public static func copyBack(from shared: URL, to defaultFile: URL) throws {
        guard !isRefusedLink(shared, defaultFile: defaultFile) else { throw Failure.linked }
        if startDownloadIfNeeded(shared) { throw Failure.notDownloaded }
        try write(try read(shared, followsLink: false), to: defaultFile)
    }

    /// The text of the file, read through a file coordinator so it does not race iCloud's sync. `followsLink` is false for a
    /// chosen folder's file: only a regular file is read then (D-154).
    public static func read(_ file: URL, followsLink: Bool = true) throws -> String {
        var result: Result<String, Error> = .failure(CocoaError(.fileReadUnknown))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: followsLink ? file.resolvingSymlinksInPath() : file, options: [],
                                       error: &coordinationError) { url in
            result = Result { try followsLink ? String(contentsOf: url, encoding: .utf8) : PlainFile.text(of: url) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    /// Writes the text atomically to the file a link points to, so a linked (synced) file stays linked (D-18). Without
    /// `followsLink` the text takes the place of whatever is there, never of what a link points to.
    public static func write(_ text: String, to file: URL, followsLink: Bool = true) throws {
        var result: Result<Void, Error> = .success(())
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: followsLink ? file.resolvingSymlinksInPath() : file, options: .forReplacing,
                                       error: &coordinationError) { url in
            result = Result { try text.write(to: url, atomically: true, encoding: .utf8) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    /// The date the file last changed, of the file a link points to rather than of the link.
    public static func modificationDate(of file: URL) -> Date? {
        (try? file.resolvingSymlinksInPath().resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate
    }

    /// Whether the file is in iCloud Drive and not on this Mac yet ("Optimise Mac storage"). Asks iCloud
    /// to download it; reading it now would wait for the download. A file outside iCloud is never pending.
    public static func startDownloadIfNeeded(_ file: URL, fileManager: FileManager = .default) -> Bool {
        let target = file.resolvingSymlinksInPath()
        guard let values = try? target.resourceValues(forKeys: [.isUbiquitousItemKey,
                                                                .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true,
              values.ubiquitousItemDownloadingStatus == .notDownloaded
        else { return false }
        try? fileManager.startDownloadingUbiquitousItem(at: target)
        return true
    }
}
