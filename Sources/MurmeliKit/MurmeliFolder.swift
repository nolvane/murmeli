import Foundation

/// One Murmeli folder (#200, D-107) holding the dictionary, the voice notes and the synced settings, each in its own
/// subfolder. History, statistics, corrections and models stay in Murmeli's own folder.
public enum MurmeliFolder {
    public static let dictionaryName = "Dictionary"
    public static let notesName = "Notes"
    public static let settingsName = "Settings"

    public struct Layout: Equatable, Sendable {
        public let root: URL
        public var dictionary: URL { root.appendingPathComponent(MurmeliFolder.dictionaryName, isDirectory: true) }
        public var notes: URL { root.appendingPathComponent(MurmeliFolder.notesName, isDirectory: true) }
        public var settings: URL { root.appendingPathComponent(MurmeliFolder.settingsName, isDirectory: true) }

        public init(root: URL) { self.root = root }
    }

    /// `Documents/Murmeli`, the default for a new installation.
    public static var defaultRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Murmeli", isDirectory: true)
    }

    /// Makes the root and its three subfolders; existing ones stay as they are.
    @discardableResult
    public static func create(_ root: URL) throws -> Layout {
        let layout = Layout(root: root)
        for folder in [layout.dictionary, layout.notes, layout.settings] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return layout
    }

    /// What a move left behind: the file names that stayed where they were.
    public struct Moved: Equatable, Sendable {
        public var count = 0
        public var failed: [String] = []
    }

    /// The file names of Murmeli's notes and meetings in a folder, as the notes list shows them: by their names
    /// (`VoiceNote.isListed`), regular files only (D-154).
    public static func notes(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { VoiceNote.isListed($0) && PlainFile.isRegular(folder.appendingPathComponent($0)) }.sorted()
    }

    /// Moves Murmeli's notes and meetings of `source` (`notes(in:)`) into `target`, never over a
    /// file: a taken name gets ` 2`, ` 3`. Every other file stays, other Markdown files included (#285, D-148). A note that can't be moved (not downloaded, no space, no access) stays where it was and is
    /// named. Same folder or no source: nothing moves.
    public static func moveNotes(from source: URL, to target: URL,
                                 trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) })
        -> Moved {
        var moved = Moved()
        guard !sameFolder(source, target) else { return moved }
        for name in notes(in: source) {
            do {
                _ = try move(source.appendingPathComponent(name), into: target, trash: trash)
                moved.count += 1
            } catch {
                moved.failed.append(name)
            }
        }
        return moved
    }

    /// Moves one named file, this Mac's settings file, when it is a regular file (D-154) and its name is free in `target`.
    /// Returns false when nothing moved.
    @discardableResult
    public static func moveFile(named name: String, from source: URL, to target: URL,
                                trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) })
        throws -> Bool {
        let file = source.appendingPathComponent(name)
        guard !sameFolder(source, target), PlainFile.isRegular(file),
              !FileManager.default.fileExists(atPath: target.appendingPathComponent(name).path) else { return false }
        _ = try move(file, into: target, trash: trash)
        return true
    }

    /// Moves one file into `folder` under a free name: renamed on the same disk; across disks copied, checked byte
    /// for byte and the original moved to the Trash. Returns the new file.
    public static func move(_ file: URL, into folder: URL,
                            trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) })
        throws -> URL {
        let target = try freeName(for: file.lastPathComponent, in: folder)
        let manager = FileManager.default
        if sameVolume(file, folder) {
            try manager.moveItem(at: file, to: target)
            return target
        }
        try manager.copyItem(at: file, to: target)
        guard manager.contentsEqual(atPath: file.path, andPath: target.path) else {
            try? manager.removeItem(at: target)
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            try trash(file)
        } catch {
            // The original stays: no second copy in the new place.
            try? manager.removeItem(at: target)
            throw error
        }
        return target
    }

    /// `name`, or `name 2`, `name 3` … before its extension, whichever is not taken in `folder`.
    public static func freeName(for name: String, in folder: URL) throws -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        for number in 1...999 {
            let candidate = number == 1 ? name : "\(base) \(number)" + (ext.isEmpty ? "" : ".\(ext)")
            let url = folder.appendingPathComponent(candidate)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    public static func sameFolder(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.resolvingSymlinksInPath().path == b.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private static func sameVolume(_ file: URL, _ folder: URL) -> Bool {
        let a = try? file.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let b = try? folder.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard let a, let b else { return false }
        return a.isEqual(b)
    }
}
