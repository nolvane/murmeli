import Foundation
import Testing
@testable import MurmeliKit

/// D-153
struct ModelRevisionTests {
    @Test("A new model gets the fixed version, one that is there keeps its own", arguments: [
        (false, nil, "abc"), (true, nil, "main"), (true, "def\n", "def"), (true, "abc", "abc"), (true, " \n", "main"),
    ] as [(Bool, String?, String)])
    func revision(folderExists: Bool, marker: String?, expected: String) {
        #expect(ModelRevision.revision(pinned: "abc", folderExists: folderExists, marker: marker) == expected)
    }

    @Test("Read from the model's folder")
    func folder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-revision-\(UUID().uuidString)")
        #expect(ModelRevision.revision(pinned: "abc", in: folder) == "abc")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(ModelRevision.revision(pinned: "abc", in: folder) == "main")
        try Data("def\n".utf8).write(to: folder.appendingPathComponent(ModelRevision.marker))
        #expect(ModelRevision.revision(pinned: "abc", in: folder) == "def")
    }
}
