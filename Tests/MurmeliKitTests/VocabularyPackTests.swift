import AppKit
import Foundation
import Testing
@testable import MurmeliKit

@Suite("Vocabulary packs (#110, D-68)")
struct VocabularyPackTests {
    private let packLine = VocabularyPack.line(for: "developer")
    /// A word of the bundled pack, taken from it so the test names no product itself.
    private var packWord: String { VocabularyPack.developer.words.first { $0.contains(where: \.isUppercase) }! }

    @Test("A pack's words are boosted but are not your own words")
    func boostedNotOwn() {
        let dictionary = UserDictionary.parse("Kubernetes\nmac book -> MacBook\n\(packLine)\n")
        #expect(dictionary.terms == ["Kubernetes"])
        #expect(dictionary.packs == ["developer"])
        #expect(dictionary.boostTerms.contains(packWord))
        #expect(dictionary.boostTerms.prefix(2) == ["Kubernetes", "MacBook"])
        #expect(dictionary.boostTerms.filter { $0.lowercased() == "kubernetes" }.count == 1)
        #expect(!UserDictionary.parse("Kubernetes\n").boostTerms.contains(packWord))
    }

    @Test("Pack ids are read in any case; an unknown one is kept but adds nothing")
    func ids() {
        #expect(UserDictionary.parse("# murmeli PACK:  Developer ").packs == ["developer"])
        #expect(UserDictionary.parse("#Murmeli pack: developer # my packs").packs == ["developer"])
        let unknown = UserDictionary.parse("# Murmeli pack: later\n")
        #expect(unknown.packs == ["later"])
        #expect(unknown.boostTerms.isEmpty)
        #expect(UserDictionary.parse("# Murmeli dictionary\n# pack: developer\n").packs.isEmpty)
    }

    @Test("Adding and removing a pack changes only its line; your own words stay")
    func addAndRemove() {
        var file = DictionaryFile(text: "# my words\n# Murmeli packs I tried\n\(packWord)\r\n")
        file.addPack("developer")
        #expect(file.text == "# my words\n# Murmeli packs I tried\n\(packWord)\r\n\(packLine)\n")
        file.addPack("Developer")
        #expect(file.text == "# my words\n# Murmeli packs I tried\n\(packWord)\r\n\(packLine)\n")
        file.removePack("developer")
        #expect(file.text == "# my words\n# Murmeli packs I tried\n\(packWord)\r\n")
        #expect(file.dictionary.terms == [packWord])
    }

    @Test("Importing a file with a pack line turns the pack on, once")
    func importTurnsOn() {
        var file = DictionaryFile(text: "Zürichsee\n")
        let first = file.add(contentsOf: "# Murmeli pack: Developer\nKubernetes\n")
        #expect(first == DictionaryFile.ImportResult(added: 1, duplicates: 0, invalid: 0, packs: 1))
        #expect(file.dictionary.packs == ["developer"])
        let second = file.add(contentsOf: "# Murmeli pack: developer\n# Murmeli pack: later\n")
        #expect(second == DictionaryFile.ImportResult(added: 0, duplicates: 1, invalid: 0, packs: 0))
        #expect(file.dictionary.packs == ["developer", "later"])
    }

    @Test("A pack word the model wrote in another case gets the pack's spelling, without a count; yours wins")
    func spelling() {
        let dictionary = UserDictionary.parse(packLine)
        let lower = packWord.lowercased()
        let (text, hits) = TextPostProcessor.processCounting("I pushed it to \(lower) today.", dictionary: dictionary)
        #expect(text == "I pushed it to \(packWord) today.")
        #expect(hits.terms.isEmpty)
        #expect(TextPostProcessor.process("I pushed it to \(lower) today.", dictionary: .empty) == "I pushed it to \(lower) today.")
        let mine = UserDictionary.parse("\(packLine)\nmy tool -> \(lower)\n")
        #expect(TextPostProcessor.process("I pushed it to my tool today.", dictionary: mine) == "I pushed it to \(lower) today.")
    }

    @Test("A correction to a pack word is not added to your own words")
    func corrections() {
        var learning = CorrectionLearning()
        let pair = CorrectionPair(wrong: "Wrong Spelling", right: packWord)
        let dictionary = UserDictionary.parse(packLine)
        #expect(learning.count(pair, now: Date(), dictionary: dictionary, isKnownWord: { _ in false }) == .ignored)
        #expect(learning.count(pair, now: Date(), dictionary: .empty, isKnownWord: { _ in false }) == .counted)
    }

    /// The check of every bundled pack (AC16): an ordinary word in any of the five languages, a word under 3
    /// characters, a duplicate or too many words fails. An entry is an ordinary word when the spell checker accepts
    /// its lowercase form ("express", "swift", also "rest" for REST and the Italian "api" for API), since the pack's
    /// spelling is applied whatever the case.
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
        languages.filter { language in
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
        #expect(!Self.ordinaryIn("REST", languages: languages).isEmpty)
        #expect(!Self.ordinaryIn("API", languages: languages).isEmpty)
        #expect(Self.ordinaryIn("Quorvex", languages: languages).isEmpty)
    }
}
