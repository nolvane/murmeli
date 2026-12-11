import AppKit
import Foundation
import Testing
@testable import MurmeliKit

@Suite("Vocabulary packs (#110, D-68)")
struct VocabularyPackTests {
    private let packLine = VocabularyPack.line(for: "developer")

    @Test("A pack's words are boosted but are not your own words")
    func boostedNotOwn() {
        let dictionary = UserDictionary.parse("Kubernetes\nmac book -> MacBook\n\(packLine)\n")
        #expect(dictionary.terms == ["Kubernetes"])
        #expect(dictionary.packs == ["developer"])
        #expect(dictionary.boostTerms.contains("GitHub"))
        #expect(dictionary.boostTerms.prefix(2) == ["Kubernetes", "MacBook"])
        #expect(dictionary.boostTerms.filter { $0.lowercased() == "kubernetes" }.count == 1)
        #expect(!UserDictionary.parse("Kubernetes\n").boostTerms.contains("GitHub"))
    }

    @Test("Pack ids are read in any case; an unknown one is kept but adds nothing")
    func ids() {
        #expect(UserDictionary.parse("# murmeli PACK:  Developer ").packs == ["developer"])
        let unknown = UserDictionary.parse("# Murmeli pack: later\n")
        #expect(unknown.packs == ["later"])
        #expect(unknown.boostTerms.isEmpty)
        #expect(UserDictionary.parse("# Murmeli dictionary\n# pack: developer\n").packs.isEmpty)
    }

    @Test("Adding and removing a pack changes only its line; your own words stay")
    func addAndRemove() {
        var file = DictionaryFile(text: "# my words\nGitHub\r\n")
        file.addPack("developer")
        #expect(file.text == "# my words\nGitHub\r\n\(packLine)\n")
        file.addPack("Developer")
        #expect(file.text == "# my words\nGitHub\r\n\(packLine)\n")
        file.removePack("developer")
        #expect(file.text == "# my words\nGitHub\r\n")
        #expect(file.dictionary.terms == ["GitHub"])
    }

    @Test("Importing a file with a pack line turns the pack on, once")
    func importTurnsOn() {
        var file = DictionaryFile(text: "Zürichsee\n")
        let first = file.add(contentsOf: "# Murmeli pack: Developer\nKubernetes\n")
        #expect(first == DictionaryFile.ImportResult(added: 1, duplicates: 0, invalid: 0, packs: 1))
        #expect(file.dictionary.packs == ["developer"])
        let second = file.add(contentsOf: "# Murmeli pack: developer\n")
        #expect(second == DictionaryFile.ImportResult(added: 0, duplicates: 1, invalid: 0, packs: 0))
    }

    @Test("A pack word the model wrote in another case gets the pack's spelling, without a count")
    func spelling() {
        let dictionary = UserDictionary.parse(packLine)
        let (text, hits) = TextPostProcessor.processCounting("I pushed it to github and asked about graphql.",
                                                             dictionary: dictionary)
        #expect(text == "I pushed it to GitHub and asked about GraphQL.")
        #expect(hits.terms.isEmpty)
        #expect(TextPostProcessor.process("I pushed it to github.", dictionary: .empty) == "I pushed it to github.")
    }

    @Test("A correction to a pack word is not added to your own words")
    func corrections() {
        var learning = CorrectionLearning()
        let pair = CorrectionPair(wrong: "Get Hub", right: "GitHub")
        let dictionary = UserDictionary.parse(packLine)
        #expect(learning.count(pair, now: Date(), dictionary: dictionary, isKnownWord: { _ in false }) == .ignored)
        #expect(learning.count(pair, now: Date(), dictionary: .empty, isKnownWord: { _ in false }) == .counted)
    }

    /// The check of every bundled pack (AC16): an ordinary word in any of the five languages, a word under 3
    /// characters, a duplicate or too many words fails. An entry is an ordinary word when the spell checker accepts
    /// its lowercase form ("express", "swift"); all-capital acronyms are never ordinary words.
    @Test("Every bundled pack holds only special words")
    func packsHoldOnlySpecialWords() throws {
        let languages = ["en", "de", "fr", "it", "es"]
        let available = NSSpellChecker.shared.availableLanguages
        for language in languages {
            try #require(available.contains { $0 == language || $0.hasPrefix(language + "_") },
                         "the \(language) spelling dictionary is missing, so the pack check can't run")
        }
        for pack in VocabularyPack.bundled {
            #expect(pack.words.count <= VocabularyPack.maximumWords, "\(pack.id) has \(pack.words.count) words")
            #expect(Set(pack.words.map { $0.lowercased() }).count == pack.words.count, "\(pack.id) has a duplicate")
            for word in pack.words {
                #expect(word.count >= 3, "\(pack.id): \(word) is shorter than 3 characters")
                #expect(Self.ordinaryIn(word, languages: languages).isEmpty,
                        "\(pack.id): \(word) is an ordinary word in \(Self.ordinaryIn(word, languages: languages))")
            }
        }
    }

    static func ordinaryIn(_ word: String, languages: [String]) -> [String] {
        if word == word.uppercased(), word.contains(where: \.isLetter) { return [] }
        return languages.filter { language in
            NSSpellChecker.shared.checkSpelling(of: word.lowercased(), startingAt: 0, language: language, wrap: false,
                                                inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
    }

    @Test("The pack check catches ordinary words")
    func checkCatchesOrdinaryWords() {
        let languages = ["en", "de", "fr", "it", "es"]
        #expect(!Self.ordinaryIn("Express", languages: languages).isEmpty)
        #expect(!Self.ordinaryIn("Swift", languages: languages).isEmpty)
        #expect(!Self.ordinaryIn("Amend", languages: languages).isEmpty)
        #expect(Self.ordinaryIn("GitHub", languages: languages).isEmpty)
        #expect(Self.ordinaryIn("JSON", languages: languages).isEmpty)
    }
}
