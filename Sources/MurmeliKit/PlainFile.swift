import Foundation

/// Files in folders that others may write into too: a synced or shared folder (D-154). Murmeli lists, reads, writes and opens
/// only regular files there, never a link, an alias or a folder in a file's place.
public enum PlainFile {
    public enum Failure: Error, Equatable {
        /// A link, a folder or something else in the file's place.
        case notRegular
    }

    /// Whether the entry itself is a regular file: no link, no Finder alias, no folder. False when nothing is there.
    public static func isRegular(_ url: URL) -> Bool {
        // A fresh URL: a listed one remembers what it was when it was listed.
        let url = URL(fileURLWithPath: url.path)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true && values.isAliasFile != true
    }

    /// Whether a link stands in the file's place, wherever it points and also when nothing is there.
    public static func isLink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    /// Opens a regular file for reading and nothing else, decided on the opened file itself, so an exchange in between can't
    /// matter.
    public static func open(_ url: URL) throws -> FileHandle {
        // Not blocking, so a pipe in the file's place doesn't hold the reader.
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno == ELOOP { throw Failure.notRegular }
            throw CocoaError(errno == ENOENT ? .fileReadNoSuchFile : .fileReadUnknown)
        }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(descriptor)
            throw Failure.notRegular
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    public static func contents(of url: URL) throws -> Data {
        let handle = try open(url)
        defer { try? handle.close() }
        return try handle.readToEnd() ?? Data()
    }

    /// The file's text, UTF-8 only.
    public static func text(of url: URL) throws -> String {
        guard let text = String(data: try contents(of: url), encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        return text
    }
}
