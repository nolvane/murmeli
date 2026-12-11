import Testing
@testable import MurmeliKit

// D-18: the dictionary is edited line by line, so everything the edit does not touch stays.
@Suite("Editing the dictionary file", .timeLimit(.minutes(1)))
struct DictionaryFileTests {

    static let sample = """
        # My words
        Kubernetes

        Zürichsee
        # Replacements
        mac book -> MacBook
        neue Zeile → \\n

        """

    private func lines(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
    }

    @Test("AC1: the file's entries are what the dictionary parser reads")
    func entriesMatchParser() {
        let file = DictionaryFile(text: Self.sample)
        #expect(file.dictionary == UserDictionary.parse(Self.sample))
        #expect(file.dictionary.terms == ["Kubernetes", "Zürichsee"])
        #expect(file.dictionary.replacements.count == 2)
    }

    @Test("AC2: adding a word appends one line and leaves the rest as it was")
    func addsWord() throws {
        var file = DictionaryFile(text: Self.sample)
        try file.add(.term("Brönnimann"))
        #expect(file.text == Self.sample + "Brönnimann\n")
        #expect(file.dictionary.terms.contains("Brönnimann"))
    }

    @Test("AC2: adding to a file without a final line break ends the old last line first")
    func addsToFileWithoutFinalNewline() throws {
        var file = DictionaryFile(text: "Kubernetes")
        try file.add(.term("Zürichsee"))
        #expect(file.text == "Kubernetes\nZürichsee\n")
    }

    @Test("AC3: adding, changing and removing a rule touches exactly that line")
    func editsRule() throws {
        var file = DictionaryFile(text: Self.sample)
        let rule = DictionaryReplacement(pattern: "mac book", replacement: "MacBook")
        let changed = DictionaryReplacement(pattern: "mac book", replacement: "MacBook Air")

        try file.replace(.replacement(rule), with: .replacement(changed))
        var expected = lines(Self.sample)
        expected[5] = "mac book -> MacBook Air"
        #expect(lines(file.text) == expected)

        try file.remove(.replacement(changed))
        expected.remove(at: 5)
        #expect(lines(file.text) == expected)

        try file.add(.replacement(DictionaryReplacement(pattern: "murmel", replacement: "Murmeli")))
        #expect(file.text.hasSuffix("neue Zeile → \\n\nmurmel -> Murmeli\n"))
    }

    @Test("AC4: comments, blank lines, arrows and order of the other lines stay")
    func keepsOtherLines() throws {
        var file = DictionaryFile(text: Self.sample)
        try file.replace(.term("kubernetes"), with: .term("K8s"))
        try file.remove(.term("Zürichsee"))
        #expect(file.text == """
            # My words
            K8s

            # Replacements
            mac book -> MacBook
            neue Zeile → \\n

            """)
    }

    @Test("AC4: a file with Windows or old Mac line endings keeps them")
    func keepsLineEndings() throws {
        let text = "# words\r\nKubernetes\r\nZürichsee\rmac book -> MacBook\r\n"
        var file = DictionaryFile(text: text)
        #expect(file.dictionary == UserDictionary.parse(text))
        #expect(file.dictionary.terms == ["Kubernetes", "Zürichsee"])

        try file.remove(.term("Zürichsee"))
        #expect(file.text == "# words\r\nKubernetes\r\nmac book -> MacBook\r\n")
        try file.add(.term("Brönnimann"))
        #expect(file.text == "# words\r\nKubernetes\r\nmac book -> MacBook\r\nBrönnimann\r\n")
    }

    @Test("AC4: removing a word also removes its duplicates, which would show up otherwise")
    func removesDuplicateSpellings() throws {
        var file = DictionaryFile(text: "Murmeli\nKubernetes\nmurmeli\n")
        try file.remove(.term("Murmeli"))
        #expect(file.text == "Kubernetes\n")
    }

    @Test("AC5: line breaks, tabs and backslashes round-trip through the file")
    func escapesSpecialCharacters() throws {
        var file = DictionaryFile(text: "")
        let rules = [
            DictionaryReplacement(pattern: "neuer Absatz", replacement: "\n\n"),
            DictionaryReplacement(pattern: "tab", replacement: "\t"),
            DictionaryReplacement(pattern: "path", replacement: "C:\\Users"),
            DictionaryReplacement(pattern: "literal", replacement: "x\\n and y\\\\"),
            DictionaryReplacement(pattern: "weg", replacement: ""),
        ]
        for rule in rules { try file.add(.replacement(rule)) }
        #expect(file.text == "neuer Absatz -> \\n\\n\ntab -> \\t\npath -> C:\\Users\n"
            + "literal -> x\\\\n and y\\\\\\\nweg ->\n")
        #expect(file.dictionary.replacements == rules)
    }

    @Test("AC6: entries the file cannot hold are refused and leave it unchanged")
    func refusesInvalidEntries() {
        let invalid: [(DictionaryEntry, DictionaryFile.EditError)] = [
            (.term("   "), .empty),
            (.term("# heading"), .invalidCharacters),
            (.term("a -> b"), .invalidCharacters),
            (.term("a → b"), .invalidCharacters),
            (.term("kubernetes"), .duplicateTerm),
            (.replacement(DictionaryReplacement(pattern: " ", replacement: "x")), .empty),
            (.replacement(DictionaryReplacement(pattern: "#x", replacement: "x")), .invalidCharacters),
            (.replacement(DictionaryReplacement(pattern: "a -> b", replacement: "x")), .invalidCharacters),
            (.replacement(DictionaryReplacement(pattern: "Mac Book", replacement: "x")), .duplicateRule),
        ]
        for (entry, error) in invalid {
            var file = DictionaryFile(text: Self.sample)
            #expect(throws: error) { try file.add(entry) }
            #expect(file.text == Self.sample)
        }
    }

    @Test("AC6: a word can change its own spelling, a rule its own replacement")
    func allowsEditingItself() throws {
        var file = DictionaryFile(text: Self.sample)
        try file.replace(.term("Kubernetes"), with: .term("kubernetes"))
        try file.replace(.replacement(DictionaryReplacement(pattern: "mac book", replacement: "MacBook")),
                         with: .replacement(DictionaryReplacement(pattern: "Mac Book", replacement: "MacBook")))
        #expect(file.dictionary.terms.first == "kubernetes")
        #expect(file.dictionary.replacements.first?.pattern == "Mac Book")
    }

    @Test("AC6: spaces around words and rules are trimmed, as the parser trims them")
    func trimsSpaces() throws {
        var file = DictionaryFile(text: "")
        try file.add(.term("  Zürichsee "))
        try file.add(.replacement(DictionaryReplacement(pattern: " mac book ", replacement: " MacBook ")))
        #expect(file.text == "Zürichsee\nmac book -> MacBook\n")
    }

    @Test("AC7: an edit keeps a line written meanwhile in a text editor")
    func keepsLinesAddedMeanwhile() throws {
        let edited = Self.sample + "Brönnimann\n"
        var file = DictionaryFile(text: edited)
        try file.remove(.term("Kubernetes"))
        #expect(file.text.contains("Brönnimann\n"))
        #expect(file.dictionary.terms == ["Zürichsee", "Brönnimann"])
    }

    @Test("AC7: an entry that is no longer in the file cannot be changed or removed")
    func failsOnVanishedEntry() {
        var file = DictionaryFile(text: Self.sample)
        #expect(throws: DictionaryFile.EditError.notFound) { try file.remove(.term("Brönnimann")) }
        #expect(throws: DictionaryFile.EditError.notFound) {
            try file.replace(.replacement(DictionaryReplacement(pattern: "x", replacement: "y")), with: .term("z"))
        }
        #expect(file.text == Self.sample)
    }
}
