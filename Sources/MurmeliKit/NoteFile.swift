import Foundation

/// Writing a note that exists, voice notes and meetings alike (#285, D-148).
public enum NoteFile {
    /// Puts `text` in place of the file's text and keeps everything else that belongs to the file: its Finder tags and other
    /// attributes, its permissions and the date it was made. The new text is written next to it first, then the two are
    /// exchanged, so a crash leaves the old text or the new one, never half of it. Call it inside a coordinated write. Only a
    /// regular file is replaced: a link or a folder in its place throws (D-154).
    public static func replace(_ text: String, at file: URL) throws {
        let manager = FileManager.default
        let data = Data(text.utf8)
        // The folder may be reached through a link of your own; the file itself may not be one.
        let target = file.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(file.lastPathComponent)
        if !PlainFile.isRegular(target) {
            guard !PlainFile.isLink(target), !manager.fileExists(atPath: target.path) else { throw PlainFile.Failure.notRegular }
            return try data.write(to: target, options: .atomic)
        }
        if (try? exchange(data, target)) != nil { return }
        // A disk that can't exchange files: the text matters most, and the date is kept by hand.
        let created = try? URL(fileURLWithPath: target.path).resourceValues(forKeys: [.creationDateKey]).creationDate
        try data.write(to: target, options: .atomic)
        if let created { try? manager.setAttributes([.creationDate: created], ofItemAtPath: target.path) }
    }

    private static func exchange(_ data: Data, _ target: URL) throws {
        let manager = FileManager.default
        let folder = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { try? manager.removeItem(at: folder) }
        let fresh = folder.appendingPathComponent(target.lastPathComponent)
        try data.write(to: fresh)
        _ = try manager.replaceItemAt(target, withItemAt: fresh)
    }

    /// Whether two paths are the same file: on a disk that ignores case, "Call garage.md" and "call garage.md" are.
    public static func isSame(_ a: URL, _ b: URL) -> Bool {
        func identity(_ url: URL) -> NSObject? {
            var url = url
            url.removeAllCachedResourceValues()
            return (try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier as? NSObject
        }
        guard let first = identity(a), let second = identity(b) else { return false }
        return first.isEqual(second)
    }
}
