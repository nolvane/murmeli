import Foundation

/// Moves files that earlier versions kept somewhere else into Murmeli's own folder, once.
public enum FolderMigration {
    /// Moves `old` to `new` when `old` exists and `new` does not. Returns true when it moved.
    @discardableResult
    public static func move(_ old: URL, to new: URL, fileManager: FileManager = .default) throws -> Bool {
        guard fileManager.fileExists(atPath: old.path), !fileManager.fileExists(atPath: new.path) else {
            return false
        }
        try fileManager.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.moveItem(at: old, to: new)
        return true
    }

    /// Removes each folder, in order, if nothing is left in it but Finder's `.DS_Store`.
    public static func removeIfEmpty(_ folders: [URL], fileManager: FileManager = .default) {
        for folder in folders {
            guard let contents = try? fileManager.contentsOfDirectory(atPath: folder.path),
                  contents.allSatisfy({ $0 == ".DS_Store" })
            else { continue }
            try? fileManager.removeItem(at: folder)
        }
    }
}
