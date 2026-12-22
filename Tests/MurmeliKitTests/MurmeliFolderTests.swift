import Foundation
import Testing
@testable import MurmeliKit

struct MurmeliFolderTests {
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-folder-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, _ name: String, in folder: URL) {
        try? Data(text.utf8).write(to: folder.appendingPathComponent(name))
    }

    private func read(_ name: String, in folder: URL) -> String? {
        try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }

    @Test func createsTheThreeSubfolders() throws {
        let root = folder().appendingPathComponent("Murmeli")
        let layout = try MurmeliFolder.create(root)
        for sub in [layout.dictionary, layout.notes, layout.settings] {
            var isFolder: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: sub.path, isDirectory: &isFolder) && isFolder.boolValue)
        }
        #expect(layout.dictionary.lastPathComponent == "Dictionary")
        #expect(layout.notes.lastPathComponent == "Notes")
        #expect(layout.settings.lastPathComponent == "Settings")
        // Again: nothing changes, nothing fails.
        _ = try MurmeliFolder.create(root)
    }

    @Test func movesNotesNeverOverAFile() {
        let source = folder(), target = folder()
        write("Garage\n", "2026-12-07 14.40 Garage.md", in: source)
        write("Plan\n", "2026-12-07 14.32 Plan.md", in: source)
        write("keep", "notes.txt", in: source)
        write("keep", "README.md", in: source)
        write("keep", "2026-12-07 Diary.md", in: source)
        write("keep", "2026-13-40 14.40 No date.md", in: source)
        write("Theirs\n", "2026-12-07 14.40 Garage.md", in: target)
        let moved = MurmeliFolder.moveNotes(from: source, to: target)
        #expect(moved == MurmeliFolder.Moved(count: 2, failed: []))
        #expect(read("2026-12-07 14.40 Garage.md", in: target) == "Theirs\n")
        #expect(read("2026-12-07 14.40 Garage 2.md", in: target) == "Garage\n")
        #expect(read("2026-12-07 14.32 Plan.md", in: target) == "Plan\n")
        // Only notes move.
        for name in ["notes.txt", "README.md", "2026-12-07 Diary.md", "2026-13-40 14.40 No date.md"] {
            #expect(read(name, in: source) == "keep")
        }
        #expect(read("2026-12-07 14.32 Plan.md", in: source) == nil)
    }

    /// D-154: what the notes list doesn't show stays: a link and a folder with a note's name.
    @Test func onlyRegularFilesMove() throws {
        let source = folder(), target = folder(), manager = FileManager.default
        write("Plan\n", "2026-12-07 14.32 Plan.md", in: source)
        write("Elsewhere\n", "other.txt", in: source)
        let link = source.appendingPathComponent("2026-12-07 15.00 Call.md"), sub = source.appendingPathComponent("2026-12-07 16.00 Folder.md")
        try manager.createSymbolicLink(at: link, withDestinationURL: source.appendingPathComponent("other.txt"))
        try manager.createDirectory(at: sub, withIntermediateDirectories: false)
        #expect(MurmeliFolder.notes(in: source) == ["2026-12-07 14.32 Plan.md"])
        #expect(MurmeliFolder.moveNotes(from: source, to: target) == MurmeliFolder.Moved(count: 1, failed: []))
        #expect(try manager.contentsOfDirectory(atPath: target.path) == ["2026-12-07 14.32 Plan.md"])
        #expect(PlainFile.isLink(link) && manager.fileExists(atPath: sub.path))
    }

    /// The settings file: moved once, never over one there, and not when a link has its name (D-154).
    @Test func movesOneNamedFile() throws {
        let source = folder(), target = folder(), name = "Murmeli Settings A.json"
        write("mine", name, in: source)
        #expect(try !MurmeliFolder.moveFile(named: name, from: source, to: source))
        #expect(try MurmeliFolder.moveFile(named: name, from: source, to: target))
        #expect(read(name, in: target) == "mine" && read(name, in: source) == nil)
        #expect(try !MurmeliFolder.moveFile(named: name, from: source, to: target))
        write("newer", name, in: source)
        #expect(try !MurmeliFolder.moveFile(named: name, from: source, to: target))
        #expect(read(name, in: target) == "mine" && read(name, in: source) == "newer")
        write("other", "other.json", in: source)
        let link = source.appendingPathComponent("Murmeli Settings B.json"), empty = folder()
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source.appendingPathComponent("other.json"))
        #expect(try !MurmeliFolder.moveFile(named: "Murmeli Settings B.json", from: source, to: empty))
        #expect(PlainFile.isLink(link))
        #expect(try FileManager.default.contentsOfDirectory(atPath: empty.path).isEmpty)
    }

    @Test func sameFolderOrNoSourceMovesNothing() {
        let source = folder()
        write("Garage\n", "2026-12-07 14.40 Garage.md", in: source)
        #expect(MurmeliFolder.moveNotes(from: source, to: source).count == 0)
        #expect(read("2026-12-07 14.40 Garage.md", in: source) == "Garage\n")
        #expect(MurmeliFolder.moveNotes(from: source.appendingPathComponent("gone"), to: source).count == 0)
    }

    @Test func aNoteThatCantMoveStaysAndIsNamed() throws {
        let source = folder(), target = folder()
        write("Garage\n", "2026-12-07 14.40 Garage.md", in: source)
        // The target is read-only: nothing can be put there.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: target.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path) }
        let moved = MurmeliFolder.moveNotes(from: source, to: target)
        #expect(moved.count == 0 && moved.failed == ["2026-12-07 14.40 Garage.md"])
        #expect(read("2026-12-07 14.40 Garage.md", in: source) == "Garage\n")
    }

    @Test func freeNameCountsUp() throws {
        let target = folder()
        write("x", "Murmeli Settings A.json", in: target)
        write("x", "Murmeli Settings A 2.json", in: target)
        #expect(try MurmeliFolder.freeName(for: "Murmeli Settings A.json", in: target).lastPathComponent
            == "Murmeli Settings A 3.json")
        #expect(try MurmeliFolder.freeName(for: "README", in: target).lastPathComponent == "README")
    }
}
