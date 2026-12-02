import Foundation
import Testing
@testable import MurmeliKit

/// D-25: the dictionary in a folder you choose, for example in iCloud Drive.
@Suite("Dictionary location", .timeLimit(.minutes(1)))
struct DictionaryLocationTests {
    private let root: URL
    private let defaultFile: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-location-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Murmeli"), withIntermediateDirectories: true)
        defaultFile = root.appendingPathComponent("Murmeli/Dictionary.txt")
    }

    private func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    @Test("Without a chosen folder the dictionary stays in Murmeli's folder")
    func defaultLocation() throws {
        #expect(DictionaryLocation.fileURL(folder: nil, defaultFile: defaultFile) == defaultFile)
        let shared = try folder("iCloud/Murmeli")
        #expect(DictionaryLocation.fileURL(folder: shared, defaultFile: defaultFile)
                == shared.appendingPathComponent("Dictionary.txt"))
    }

    @Test("Choosing an empty folder copies this Mac's dictionary there and keeps the local one")
    func adoptEmptyFolder() throws {
        try "Zürichsee\n".write(to: defaultFile, atomically: true, encoding: .utf8)
        let shared = try folder("iCloud/Murmeli")
        let result = try DictionaryLocation.adopt(folder: shared, current: defaultFile)
        #expect(result == .copied)
        #expect(try read(shared.appendingPathComponent("Dictionary.txt")) == "Zürichsee\n")
        #expect(try read(defaultFile) == "Zürichsee\n")
    }

    @Test("Choosing a folder that has a dictionary uses it and leaves both files alone")
    func adoptExistingDictionary() throws {
        try "Local\n".write(to: defaultFile, atomically: true, encoding: .utf8)
        let shared = try folder("iCloud/Murmeli")
        let sharedFile = shared.appendingPathComponent("Dictionary.txt")
        try "Shared\n".write(to: sharedFile, atomically: true, encoding: .utf8)
        let result = try DictionaryLocation.adopt(folder: shared, current: defaultFile)
        #expect(result == .usedExisting)
        #expect(try read(sharedFile) == "Shared\n")
        #expect(try read(defaultFile) == "Local\n")
    }

    @Test("Choosing a folder that is gone fails and creates nothing")
    func adoptMissingFolder() throws {
        try "Local\n".write(to: defaultFile, atomically: true, encoding: .utf8)
        let missing = root.appendingPathComponent("Unplugged/Murmeli", isDirectory: true)
        #expect(throws: DictionaryLocation.Failure.unreachable) {
            try DictionaryLocation.adopt(folder: missing, current: defaultFile)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Unplugged").path))
        #expect(!DictionaryLocation.isReachable(missing.appendingPathComponent("Dictionary.txt")))
        #expect(DictionaryLocation.isReachable(defaultFile))
    }

    @Test("A local dictionary that can't be read is not replaced by the template in the chosen folder")
    func adoptUnreadableCurrent() throws {
        try Data([0xFF, 0xFE, 0x00, 0xD8]).write(to: defaultFile)
        let shared = try folder("iCloud/Murmeli")
        #expect(throws: (any Error).self) { try DictionaryLocation.adopt(folder: shared, current: defaultFile) }
        #expect(!FileManager.default.fileExists(atPath: shared.appendingPathComponent("Dictionary.txt").path))
    }

    @Test("Going back to the default folder copies the shared dictionary over the local one")
    func copyBack() throws {
        try "Local\n".write(to: defaultFile, atomically: true, encoding: .utf8)
        let shared = try folder("iCloud/Murmeli")
        let sharedFile = shared.appendingPathComponent("Dictionary.txt")
        try "Local\nShared word\n".write(to: sharedFile, atomically: true, encoding: .utf8)
        try DictionaryLocation.copyBack(from: sharedFile, to: defaultFile)
        #expect(try read(defaultFile) == "Local\nShared word\n")
        #expect(try read(sharedFile) == "Local\nShared word\n")
    }

    @Test("Copying back through a linked local file keeps the link")
    func copyBackThroughSymlink() throws {
        let target = try folder("Elsewhere").appendingPathComponent("Words.txt")
        try "Old\n".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: defaultFile, withDestinationURL: target)
        let sharedFile = try folder("iCloud").appendingPathComponent("Dictionary.txt")
        try "New\n".write(to: sharedFile, atomically: true, encoding: .utf8)
        try DictionaryLocation.copyBack(from: sharedFile, to: defaultFile)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: defaultFile.path) == target.path)
        #expect(try read(target) == "New\n")
    }

    @Test("A shared dictionary that can't be read is not copied back")
    func copyBackUnreadable() throws {
        try "Local\n".write(to: defaultFile, atomically: true, encoding: .utf8)
        let gone = root.appendingPathComponent("Unplugged/Dictionary.txt")
        #expect(throws: (any Error).self) { try DictionaryLocation.copyBack(from: gone, to: defaultFile) }
        #expect(try read(defaultFile) == "Local\n")
    }

    @Test("A linked dictionary's date is the date of the file it points to")
    func modificationDateFollowsLink() throws {
        let target = try folder("iCloud").appendingPathComponent("Dictionary.txt")
        try "One\n".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)],
                                              ofItemAtPath: target.path)
        try FileManager.default.createSymbolicLink(at: defaultFile, withDestinationURL: target)
        let before = DictionaryLocation.modificationDate(of: defaultFile)
        #expect(before == Date(timeIntervalSince1970: 1_000_000))
        try "Two\n".write(to: target, atomically: true, encoding: .utf8)
        let after = DictionaryLocation.modificationDate(of: defaultFile)
        #expect(after != nil && after != before)
    }
}
