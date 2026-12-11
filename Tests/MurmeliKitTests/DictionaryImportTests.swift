import Foundation
import Testing
@testable import MurmeliKit

// #110, D-57: another dictionary file merged into this one in one edit, in the dictionary file's own format.
@Suite("Importing a dictionary file", .timeLimit(.minutes(1)))
struct DictionaryImportTests {

    static let mine = """
        # My words
        GitHub
        Zürichsee
        # Replacements
        chat gpt -> ChatGPT
        my email => name@example.com

        """

    @Test("AC2: words, replacements and snippets are added and counted")
    func addsAllKinds() {
        var file = DictionaryFile(text: Self.mine)
        let result = file.add(contentsOf: """
            Kubernetes
            j son -> JSON
            my signature => Best regards\\nAlex Example
            """)
        #expect(result == DictionaryFile.ImportResult(added: 3, duplicates: 0, invalid: 0))
        let dictionary = file.dictionary
        #expect(dictionary.terms.contains("Kubernetes"))
        #expect(dictionary.replacements.contains(DictionaryReplacement(pattern: "j son", replacement: "JSON")))
        #expect(dictionary.snippets.contains(DictionarySnippet(trigger: "my signature", text: "Best regards\nAlex Example")))
    }

    @Test("AC5: importing the same file twice adds nothing the second time")
    func secondImportAddsNothing() {
        var file = DictionaryFile(text: Self.mine)
        let other = "Kubernetes\nj son -> JSON\n"
        _ = file.add(contentsOf: other)
        let before = file.text
        let result = file.add(contentsOf: other)
        #expect(result == DictionaryFile.ImportResult(added: 0, duplicates: 2, invalid: 0))
        #expect(file.text == before)
    }

    @Test("AC3: a word in another case is skipped and my spelling stays")
    func wordInOtherCase() {
        var file = DictionaryFile(text: Self.mine)
        let result = file.add(contentsOf: "github\n")
        #expect(result.duplicates == 1)
        #expect(result.added == 0)
        #expect(file.dictionary.terms.filter { $0.lowercased() == "github" } == ["GitHub"])
    }

    @Test("AC4: a replacement or snippet whose left side I have is skipped and mine stays")
    func ruleWithSameLeftSide() {
        var file = DictionaryFile(text: Self.mine)
        let result = file.add(contentsOf: "Chat GPT -> chatGPT\nMY EMAIL => other@example.com\n")
        #expect(result == DictionaryFile.ImportResult(added: 0, duplicates: 2, invalid: 0))
        #expect(file.text == Self.mine)
    }

    @Test("AC6: comments and blank lines are not added; my comments and line order stay")
    func commentsStay() {
        var file = DictionaryFile(text: Self.mine)
        let result = file.add(contentsOf: "# Their words\n\n   \nKubernetes\n# end\n")
        #expect(result == DictionaryFile.ImportResult(added: 1, duplicates: 0, invalid: 0))
        #expect(file.text.hasPrefix(Self.mine))
        #expect(!file.text.contains("Their words"))
        #expect(file.text == Self.mine + "Kubernetes\n")
    }

    @Test("AC6: a file without a line break at its end keeps its lines")
    func noTrailingLineBreak() {
        var file = DictionaryFile(text: "# Mine\nGitHub")
        _ = file.add(contentsOf: "# Theirs\nKubernetes")
        #expect(file.text == "# Mine\nGitHub\nKubernetes\n")
    }

    @Test("A byte order mark at the start is not part of the first word")
    func byteOrderMark() {
        var file = DictionaryFile(text: Self.mine)
        let result = file.add(contentsOf: "\u{FEFF}GitHub\nKubernetes\n")
        #expect(result == DictionaryFile.ImportResult(added: 1, duplicates: 1, invalid: 0))
        #expect(!file.text.unicodeScalars.contains("\u{FEFF}"))
    }

    @Test("Duplicates inside the imported file count once as added")
    func duplicatesInsideTheFile() {
        var file = DictionaryFile(text: "")
        let result = file.add(contentsOf: "Kubernetes\nkubernetes\n")
        #expect(result == DictionaryFile.ImportResult(added: 1, duplicates: 1, invalid: 0))
    }

    @Test("AC7: a text without entries adds nothing")
    func noEntries() {
        var file = DictionaryFile(text: Self.mine)
        #expect(file.add(contentsOf: "") == DictionaryFile.ImportResult(added: 0, duplicates: 0, invalid: 0))
        #expect(file.add(contentsOf: "# only a comment\n\n") == DictionaryFile.ImportResult(added: 0, duplicates: 0, invalid: 0))
        #expect(file.text == Self.mine)
    }

    @Test("Windows line endings are read like any other")
    func windowsLineEndings() {
        var file = DictionaryFile(text: Self.mine)
        let result = file.add(contentsOf: "Kubernetes\r\nj son -> JSON\r\n")
        #expect(result.added == 2)
        #expect(file.dictionary.terms.contains("Kubernetes"))
        // The file keeps its own line ending.
        #expect(!file.text.contains("\r"))
    }

    @Test("1,000 entries go into a 1,000 line file in under a second")
    func largeImportIsFast() {
        let mineText = (0..<1_000).map { "Mine\($0)" }.joined(separator: "\n") + "\n"
        let other = (0..<1_000).map { "Theirs\($0)" }.joined(separator: "\n")
        var file = DictionaryFile(text: mineText)
        let start = Date()
        let result = file.add(contentsOf: other)
        #expect(result.added == 1_000)
        #expect(Date().timeIntervalSince(start) < 1)
    }
}
