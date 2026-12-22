import Foundation
import MurmeliKit
import Testing

/// #285 (D-148): saving a note keeps what belongs to its file.
struct NoteFileTests {
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-note-file-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func attribute(_ name: String, of file: URL) -> Data? {
        let size = getxattr(file.path, name, nil, 0, 0, 0)
        guard size >= 0 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(file.path, name, $0.baseAddress, size, 0, 0) }
        return read == size ? data : nil
    }

    @Test("A save keeps tags, other attributes, permissions and the creation date, and changes the text")
    func keepsWhatBelongsToTheFile() throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("2026-12-07 14.40 Garage.md")
        try Data("Garage\n".utf8).write(to: file)
        let made = Date(timeIntervalSince1970: 1_700_000_000)
        try (file as NSURL).setResourceValue(["Important"], forKey: .tagNamesKey)
        let own = Data("kept".utf8)
        #expect(own.withUnsafeBytes { setxattr(file.path, "app.example.mark", $0.baseAddress, own.count, 0, 0) } == 0)
        try FileManager.default.setAttributes([.creationDate: made, .modificationDate: made, .posixPermissions: 0o640], ofItemAtPath: file.path)

        for text in ["Garage\n\nAsk about the tires.\n", "Garage\n\nAsk about the brakes.\n"] {
            try NoteFile.replace(text, at: file)
            #expect(try String(contentsOf: file, encoding: .utf8) == text)
        }
        let values = try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.tagNamesKey, .creationDateKey, .contentModificationDateKey])
        #expect(values.tagNames == ["Important"])
        #expect(attribute("app.example.mark", of: file) == own)
        #expect(values.creationDate == made)
        #expect(try #require(values.contentModificationDate) > made, "a save counts as a change")
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o640)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [file.lastPathComponent], "nothing left beside it")
    }

    @Test("A file that is gone is written anew, as before")
    func writesAMissingFile() throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("2026-12-07 14.40 Garage.md")
        try NoteFile.replace("Garage\n", at: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "Garage\n")
    }

    @Test("A folder that is gone fails")
    func failsWithoutAFolder() {
        #expect(throws: (any Error).self) {
            try NoteFile.replace("Garage\n", at: folder().appendingPathComponent("gone/Garage.md"))
        }
    }

    @Test("The same file under another spelling, and another file")
    func sameFile() throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Call garage.md"), other = folder.appendingPathComponent("Plan.md")
        try Data("a".utf8).write(to: file)
        try Data("a".utf8).write(to: other)
        #expect(NoteFile.isSame(file, file))
        #expect(!NoteFile.isSame(file, other))
        #expect(!NoteFile.isSame(file, folder.appendingPathComponent("gone.md")))
        let lower = folder.appendingPathComponent("call garage.md")
        // A disk that respects case has no such file.
        if FileManager.default.fileExists(atPath: lower.path) { #expect(NoteFile.isSame(file, lower)) }
    }
}
