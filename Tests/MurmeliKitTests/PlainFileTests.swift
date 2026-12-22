import Foundation
import MurmeliKit
import Testing

/// D-154: in a folder others may write into, only regular files count.
struct PlainFileTests {
    private let folder: URL
    private let file: URL
    private let link: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-plain-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appendingPathComponent("Elsewhere.txt")
        link = folder.appendingPathComponent("2026-12-22 10.00 Call.md")
        try Data("Zürich\n".utf8).write(to: file)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    }

    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    @Test("A file is regular; a link, a Finder alias, a folder and nothing are not")
    func isRegular() throws {
        let alias = folder.appendingPathComponent("Alias.md")
        try URL.writeBookmarkData(try file.bookmarkData(options: .suitableForBookmarkFile), to: alias)
        #expect(PlainFile.isRegular(file))
        for other in [link, alias, folder, folder.appendingPathComponent("Gone.md")] { #expect(!PlainFile.isRegular(other), "\(other.lastPathComponent)") }
    }

    @Test("What an address was when it was listed doesn't count, only what is there now")
    func looksAgain() throws {
        let note = folder.appendingPathComponent("Note.md")
        try Data("Note\n".utf8).write(to: note)
        let listed = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isAliasFileKey])
            .first { $0.lastPathComponent == "Note.md" })
        #expect(PlainFile.isRegular(listed))
        try FileManager.default.removeItem(at: note)
        try FileManager.default.createSymbolicLink(at: note, withDestinationURL: file)
        #expect(!PlainFile.isRegular(listed))
    }

    @Test("A link is known as one, also when it points to nothing")
    func isLink() throws {
        let dangling = folder.appendingPathComponent("Dangling.txt")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: folder.appendingPathComponent("Gone.txt"))
        #expect(PlainFile.isLink(link))
        #expect(PlainFile.isLink(dangling))
        #expect(!PlainFile.isLink(file))
        #expect(!PlainFile.isLink(folder.appendingPathComponent("Gone.txt")))
    }

    @Test("Reading takes a regular file and refuses a link, a folder, a pipe and a missing file")
    func reads() throws {
        let pipe = folder.appendingPathComponent("Pipe.md")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        #expect(try PlainFile.contents(of: file) == Data("Zürich\n".utf8))
        #expect(try PlainFile.text(of: file) == "Zürich\n")
        for other in [link, folder, pipe] { #expect(throws: PlainFile.Failure.notRegular) { try PlainFile.contents(of: other) } }
        #expect(throws: CocoaError.self) { try PlainFile.contents(of: folder.appendingPathComponent("Gone.md")) }
    }

    @Test("A text with a byte order mark reads as it always did")
    func byteOrderMark() throws {
        try Data([0xEF, 0xBB, 0xBF] + Array("Zürich\n".utf8)).write(to: file)
        #expect(try PlainFile.text(of: file) == text(file))
    }

    @Test("A note is never written through a link, nor into a link that points to nothing")
    func noteReplace() throws {
        #expect(throws: PlainFile.Failure.notRegular) { try NoteFile.replace("New\n", at: link) }
        #expect(text(file) == "Zürich\n")
        let target = folder.appendingPathComponent("Gone.txt"), dangling = folder.appendingPathComponent("Dangling.md")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: target)
        #expect(throws: PlainFile.Failure.notRegular) { try NoteFile.replace("New\n", at: dangling) }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test("A notes folder reached through a link of your own still takes notes")
    func linkedFolder() throws {
        let real = folder.appendingPathComponent("Real", isDirectory: true), linked = folder.appendingPathComponent("Linked", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: real)
        let note = linked.appendingPathComponent("Note.md")
        for body in ["One\n", "Two\n"] {
            try NoteFile.replace(body, at: note)
            #expect(text(real.appendingPathComponent("Note.md")) == body)
        }
    }

    // MARK: The dictionary of a chosen folder

    private func chosen() throws -> (own: URL, shared: URL, file: URL) {
        let own = folder.appendingPathComponent("Own/Dictionary.txt"), shared = folder.appendingPathComponent("Shared", isDirectory: true)
        for url in [own.deletingLastPathComponent(), shared] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        try Data("Local\n".utf8).write(to: own)
        return (own, shared, shared.appendingPathComponent("Dictionary.txt"))
    }

    @Test("A folder whose dictionary is a link isn't taken, and nothing is written through it")
    func adoptRefusesLink() throws {
        let (own, shared, dictionary) = try chosen()
        for target in [file, folder.appendingPathComponent("Gone.txt")] {
            try? FileManager.default.removeItem(at: dictionary)
            try FileManager.default.createSymbolicLink(at: dictionary, withDestinationURL: target)
            #expect(throws: DictionaryLocation.Failure.linked) { try DictionaryLocation.adopt(folder: shared, current: own) }
        }
        #expect(text(file) == "Zürich\n")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Gone.txt").path))
    }

    @Test("A linked dictionary of a chosen folder is copied neither into another folder nor back")
    func neverCopiesALink() throws {
        let (own, shared, dictionary) = try chosen()
        try FileManager.default.createSymbolicLink(at: dictionary, withDestinationURL: file)
        let next = shared.appendingPathComponent("Dictionary", isDirectory: true)
        try FileManager.default.createDirectory(at: next, withIntermediateDirectories: true)
        #expect(throws: DictionaryLocation.Failure.linked) { try DictionaryLocation.adopt(folder: next, current: dictionary, defaultFile: own) }
        #expect(!FileManager.default.fileExists(atPath: next.appendingPathComponent("Dictionary.txt").path))
        #expect(throws: DictionaryLocation.Failure.linked) { try DictionaryLocation.copyBack(from: dictionary, to: own) }
        #expect(text(own) == "Local\n")
    }

    @Test("Your own link in Murmeli's folder is still followed, also when its words go to a chosen folder")
    func ownLinkIsFollowed() throws {
        let (own, shared, dictionary) = try chosen()
        try FileManager.default.removeItem(at: own)
        try FileManager.default.createSymbolicLink(at: own, withDestinationURL: file)
        #expect(!DictionaryLocation.isRefusedLink(own, defaultFile: own))
        #expect(try DictionaryLocation.adopt(folder: shared, current: own) == .copied)
        #expect(text(dictionary) == "Zürich\n")
        try DictionaryLocation.write("Bern\n", to: own)
        #expect(text(file) == "Bern\n")
        #expect(PlainFile.isLink(own))
    }

    @Test("A link put there right before a read or a write is not followed")
    func readAndWriteWithoutFollowing() throws {
        let (_, _, dictionary) = try chosen()
        try FileManager.default.createSymbolicLink(at: dictionary, withDestinationURL: file)
        #expect(throws: PlainFile.Failure.notRegular) { try DictionaryLocation.read(dictionary, followsLink: false) }
        try DictionaryLocation.write("New\n", to: dictionary, followsLink: false)
        #expect(text(file) == "Zürich\n", "the link's target stays as it was")
        #expect(try DictionaryLocation.read(dictionary, followsLink: false) == "New\n")
    }
}
