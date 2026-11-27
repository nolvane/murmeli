import Foundation
import Testing
@testable import MurmeliKit

@Suite("Folder migration", .timeLimit(.minutes(1)))
struct FolderMigrationTests {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-migration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func makeFile(_ path: String, contents: String = "model") throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test("A folder from the old place is moved with its contents")
    func moves() throws {
        _ = try makeFile("Shared/Models/parakeet/weights.bin")
        let old = root.appendingPathComponent("Shared/Models/parakeet")
        let new = root.appendingPathComponent("Murmeli/Models/parakeet")
        let moved = try FolderMigration.move(old, to: new)
        #expect(moved)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(try String(contentsOf: new.appendingPathComponent("weights.bin"), encoding: .utf8) == "model")
    }

    @Test("An existing folder at the new place is kept, and nothing is moved when the old one is gone")
    func keepsExisting() throws {
        _ = try makeFile("Shared/Models/parakeet/weights.bin", contents: "old")
        _ = try makeFile("Murmeli/Models/parakeet/weights.bin", contents: "new")
        let old = root.appendingPathComponent("Shared/Models/parakeet")
        let new = root.appendingPathComponent("Murmeli/Models/parakeet")
        let moved = try FolderMigration.move(old, to: new)
        #expect(!moved)
        #expect(try String(contentsOf: new.appendingPathComponent("weights.bin"), encoding: .utf8) == "new")
        #expect(FileManager.default.fileExists(atPath: old.path))

        let missing = try FolderMigration.move(root.appendingPathComponent("Nothing"), to: root.appendingPathComponent("Else"))
        #expect(!missing)
    }

    @Test("Empty folders are removed, folders with files stay")
    func removesEmpty() throws {
        _ = try makeFile("Shared/Models/.DS_Store")
        _ = try makeFile("Other/Models/canary/weights.bin")
        let shared = root.appendingPathComponent("Shared")
        let other = root.appendingPathComponent("Other")
        FolderMigration.removeIfEmpty([
            shared.appendingPathComponent("Models"), shared,
            other.appendingPathComponent("Models"), other,
        ])
        #expect(!FileManager.default.fileExists(atPath: shared.path))
        #expect(FileManager.default.fileExists(atPath: other.appendingPathComponent("Models/canary/weights.bin").path))
    }
}
