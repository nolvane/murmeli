import Testing
@testable import MurmeliKit

// #198, D-105: Delete removes several rows; ⌘Z puts them back where they were, never twice.
@Suite("Removing and restoring dictionary entries", .timeLimit(.minutes(1)))
struct DictionaryUndoTests {

    static let sample = """
        # My words
        Kubernetes
        Brönnimann

        Zürichsee
        mac book -> MacBook
        sig => Kind regards

        """

    @Test("AC9: several entries go at once and come back at their old places")
    func removeAndRestore() throws {
        var file = DictionaryFile(text: Self.sample)
        let removal = try file.remove([.term("Brönnimann"), .term("Zürichsee"),
                                       .replacement(DictionaryReplacement(pattern: "mac book", replacement: "MacBook"))])
        #expect(file.dictionary.terms == ["Kubernetes"])
        #expect(file.dictionary.replacements.isEmpty)
        #expect(removal.count == 3)
        #expect(file.restore(removal) == 3)
        #expect(file.text == Self.sample)
    }

    @Test("AC10: an entry added again meanwhile, as in a text editor, is not put back twice")
    func skipsDuplicates() throws {
        var file = DictionaryFile(text: Self.sample)
        let removal = try file.remove([.term("Brönnimann"), .term("Zürichsee")])
        try file.add(.term("zürichsee"))
        #expect(file.restore(removal) == 1)
        #expect(file.dictionary.terms.filter { $0.lowercased() == "zürichsee" }.count == 1)
        #expect(file.dictionary.terms.contains("Brönnimann"))
    }

    @Test("AC9: a line added before the removed ones meanwhile doesn't move them away from their neighbours")
    func keepsNeighbours() throws {
        var file = DictionaryFile(text: Self.sample)
        let removal = try file.remove([.term("Brönnimann")])
        // An edit at the top of the file, as a text editor would make it.
        file = DictionaryFile(text: "# Added on another Mac\nSwiftUI\n" + file.text)
        #expect(file.restore(removal) == 1)
        let lines = file.text.components(separatedBy: "\n")
        let index = try #require(lines.firstIndex(of: "Brönnimann"))
        #expect(lines[index - 1] == "Kubernetes")
    }

    @Test("AC9: a neighbour gone too puts the line at its old position, or at the end")
    func neighbourGone() throws {
        var file = DictionaryFile(text: "a\nb\nc\n")
        let removal = try file.remove([.term("b")])
        file = DictionaryFile(text: "c\n")
        #expect(file.restore(removal) == 1)
        #expect(file.dictionary.terms == ["c", "b"])
        #expect(file.text == "c\nb\n")
    }

    @Test("Restoring into a file without a last line break ends that line first")
    func noFinalNewline() throws {
        var file = DictionaryFile(text: "a\nb")
        let removal = try file.remove([.term("a")])
        #expect(file.text == "b")
        #expect(file.restore(removal) == 1)
        #expect(file.text == "a\nb")
        var other = DictionaryFile(text: "a\nb")
        let last = try other.remove([.term("b")])
        #expect(other.restore(last) == 1)
        #expect(other.dictionary.terms == ["a", "b"])
    }

    @Test("An entry added again meanwhile is held, in any case, and restore leaves it alone (#216)")
    func heldEntriesStay() throws {
        var file = DictionaryFile(text: "Murmeltier\nkwerwex -> Quorvex\nAlpen")
        let removal = try file.remove([.term("Murmeltier"), .term("Alpen")])
        try file.add(.term("MURMELTIER"))
        let dictionary = file.dictionary
        #expect(dictionary.holds(.term("murmeltier")))
        #expect(!dictionary.holds(.term("Alpen")))
        #expect(dictionary.holds(.replacement(DictionaryReplacement(pattern: "KWERWEX", replacement: "anything"))))
        #expect(!dictionary.holds(.replacement(DictionaryReplacement(pattern: "Quorvex", replacement: "kwerwex"))))
        #expect(file.restore(removal) == 1)
        #expect(file.dictionary.terms.sorted() == ["Alpen", "MURMELTIER"])
    }

    @Test("Copy takes what an entry writes into your text: the word, what a replacement writes, a snippet's text (#216)")
    func written() {
        #expect(DictionaryEntry.term("Murmeltier").written == "Murmeltier")
        #expect(DictionaryEntry.replacement(DictionaryReplacement(pattern: "kwerwex", replacement: "Quorvex")).written == "Quorvex")
        #expect(DictionaryEntry.snippet(DictionarySnippet(trigger: "my signature", text: "Kind regards\nAlex")).written
                == "Kind regards\nAlex")
    }

    @Test("Removing nothing that is there says so and changes nothing")
    func notFound() {
        var file = DictionaryFile(text: Self.sample)
        #expect(throws: DictionaryFile.EditError.notFound) { try file.remove([.term("Missing")]) }
        #expect(file.text == Self.sample)
    }

    @Test("AC11: search ignores case and accents; an empty search matches everything")
    func search() {
        #expect(DictionarySearch.matches("zurich", in: ["Zürichsee"]))
        #expect(DictionarySearch.matches("MAC", in: ["mac book", "MacBook"]))
        #expect(DictionarySearch.matches("book", in: ["x", "MacBook"]))
        #expect(!DictionarySearch.matches("Bern", in: ["Zürichsee"]))
        #expect(DictionarySearch.matches("  ", in: ["anything"]))
        #expect(DictionarySearch.matches(" zür ", in: ["Zürichsee"]))
    }
}
