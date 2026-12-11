import Foundation
import Testing
@testable import MurmeliKit

// #108, D-56: snippets in the dictionary file, fired only when the whole dictation is the trigger phrase.
@Suite("Snippets", .timeLimit(.minutes(1)))
struct SnippetsTests {

    static let sample = """
        # Snippets
        Kubernetes
        mac book -> MacBook
        my email => name@example.com
        my signature => Best regards\\nAlex Example\\nExample Ltd.

        """

    private let dictionary = UserDictionary.parse(sample)

    // MARK: - The file (AC1, AC6, AC7)

    @Test("AC7: a `=>` line is a snippet, its text unescaped to real line breaks")
    func parsesSnippets() {
        #expect(dictionary.snippets == [
            DictionarySnippet(trigger: "my email", text: "name@example.com"),
            DictionarySnippet(trigger: "my signature", text: "Best regards\nAlex Example\nExample Ltd."),
        ])
        #expect(dictionary.terms == ["Kubernetes"])
        #expect(dictionary.replacements.count == 1)
    }

    @Test("AC7: a rule written before snippets keeps its meaning; `=>` only counts when it comes first")
    func arrowsKeepTheirMeaning() {
        let old = UserDictionary.parse("fat arrow -> =>\narrow → =>\nlambda => x -> y\n=> text\nempty =>\n")
        #expect(old.replacements == [
            DictionaryReplacement(pattern: "fat arrow", replacement: "=>"),
            DictionaryReplacement(pattern: "arrow", replacement: "=>"),
        ])
        #expect(old.snippets == [DictionarySnippet(trigger: "lambda", text: "x -> y")])
        #expect(old.terms.isEmpty)
    }

    @Test("AC7: the first snippet for a phrase counts, whatever its case")
    func firstTriggerWins() {
        let parsed = UserDictionary.parse("my email => a@example.com\nMy Email => b@example.com\n")
        #expect(parsed.snippets == [DictionarySnippet(trigger: "my email", text: "a@example.com")])
    }

    @Test("AC1, AC7: adding a three-line snippet writes one line, reads back three lines and leaves the rest")
    func addsSnippet() throws {
        var file = DictionaryFile(text: Self.sample)
        let snippet = DictionarySnippet(trigger: "  my address ", text: "\nExample Street 1\n8000 Example\nSwitzerland\n\n")
        try file.add(.snippet(snippet))
        #expect(file.text == Self.sample + "my address => Example Street 1\\n8000 Example\\nSwitzerland\n")
        #expect(file.dictionary.snippets.last == DictionarySnippet(
            trigger: "my address", text: "Example Street 1\n8000 Example\nSwitzerland"))
        #expect(file.dictionary.snippets.last?.text.split(separator: "\n").count == 3)
    }

    @Test("AC1, AC7: changing and removing a snippet touches only its line")
    func changesAndRemovesSnippet() throws {
        var file = DictionaryFile(text: Self.sample)
        let old = DictionarySnippet(trigger: "my email", text: "name@example.com")
        try file.replace(.snippet(old), with: .snippet(DictionarySnippet(trigger: "My email", text: "new@example.com")))
        #expect(file.text == Self.sample.replacingOccurrences(of: "my email => name@example.com",
                                                              with: "My email => new@example.com"))
        try file.remove(.snippet(DictionarySnippet(trigger: "My email", text: "new@example.com")))
        #expect(file.text == Self.sample.replacingOccurrences(of: "my email => name@example.com\n", with: ""))
        #expect(throws: DictionaryFile.EditError.notFound) {
            try file.remove(.snippet(DictionarySnippet(trigger: "my phone", text: "x")))
        }
    }

    @Test("Removing a snippet also removes a later line with the same phrase, so it can't take its place")
    func removesHiddenDuplicate() throws {
        var file = DictionaryFile(text: "my email => a@example.com\nKubernetes\nMy Email => b@example.com\n")
        try file.remove(.snippet(DictionarySnippet(trigger: "my email", text: "a@example.com")))
        #expect(file.text == "Kubernetes\n")
    }

    @Test("AC6: an empty phrase, an empty text or a phrase that exists is refused and nothing is written")
    func refusesBadSnippets() {
        var file = DictionaryFile(text: Self.sample)
        #expect(throws: DictionaryFile.EditError.empty) {
            try file.add(.snippet(DictionarySnippet(trigger: "  ", text: "x")))
        }
        #expect(throws: DictionaryFile.EditError.emptyText) {
            try file.add(.snippet(DictionarySnippet(trigger: "my phone", text: " \n ")))
        }
        #expect(throws: DictionaryFile.EditError.duplicateSnippet) {
            try file.add(.snippet(DictionarySnippet(trigger: "MY EMAIL", text: "x")))
        }
        #expect(throws: DictionaryFile.EditError.invalidCharacters) {
            try file.add(.snippet(DictionarySnippet(trigger: "a => b", text: "x")))
        }
        #expect(file.text == Self.sample)
    }

    @Test("`=>` in a word or a rule's left side is refused, since the file would read a snippet")
    func refusesSnippetArrowElsewhere() {
        var file = DictionaryFile(text: Self.sample)
        #expect(throws: DictionaryFile.EditError.invalidCharacters) { try file.add(.term("a=>b")) }
        #expect(throws: DictionaryFile.EditError.invalidCharacters) {
            try file.add(.replacement(DictionaryReplacement(pattern: "x => y", replacement: "z")))
        }
    }

    @Test("A snippet may keep its own phrase when only its text changes")
    func changesTextOnly() throws {
        var file = DictionaryFile(text: Self.sample)
        try file.replace(.snippet(DictionarySnippet(trigger: "my email", text: "name@example.com")),
                         with: .snippet(DictionarySnippet(trigger: "my email", text: "other@example.com")))
        #expect(file.dictionary.snippets.first?.text == "other@example.com")
    }

    // MARK: - Boosting (AC9)

    @Test("AC9: a snippet never becomes a boosted word or alias")
    func notBoosted() {
        let without = UserDictionary.parse("Kubernetes\nmac book -> MacBook\n")
        #expect(dictionary.boostTerms == without.boostTerms)
        #expect(dictionary.aliasesByTerm == without.aliasesByTerm)
    }

    // MARK: - Matching (AC2, AC3, AC4)

    private func cleaned(_ raw: String, _ dictionary: UserDictionary? = nil) -> String {
        TextPostProcessor.process(raw, dictionary: dictionary ?? self.dictionary)
    }

    @Test("AC2: the trigger alone fires, as the model writes it, in any case, with fillers before it",
          arguments: ["my email", "My email.", "MY EMAIL!", "Um, my email.", " my   email "])
    func firesAlone(raw: String) {
        #expect(Snippets.match(cleaned(raw), in: dictionary)?.text == "name@example.com")
    }

    @Test("AC3: the trigger inside a longer dictation stays as said",
          arguments: ["Send it to my email address.", "My email is broken.", "Check my email, please.",
                      "My email. My email.", "email"])
    func staysInsideSentence(raw: String) {
        #expect(Snippets.match(cleaned(raw), in: dictionary) == nil)
    }

    @Test("AC4: a replacement that changes a word of the trigger doesn't stop it")
    func replacementInTrigger() {
        let withRule = UserDictionary.parse("email -> E-Mail\nmy email => name@example.com\n")
        let text = cleaned("My email.", withRule)
        #expect(text == "My E-Mail.")
        #expect(Snippets.match(text, in: withRule)?.text == "name@example.com")
    }

    @Test("A hyphen or a space inside the phrase doesn't matter: \"e-mail\" fires for \"email\"")
    func hyphens() {
        let hyphen = UserDictionary.parse("my e-mail => name@example.com\n")
        #expect(Snippets.match("My email.", in: hyphen)?.text == "name@example.com")
        #expect(Snippets.match("My e mail", in: hyphen)?.text == "name@example.com")
        #expect(Snippets.match("My emails.", in: hyphen) == nil)
    }

    @Test("Nothing fires without snippets or for an empty dictation")
    func nothingWithoutSnippets() {
        #expect(Snippets.match("my email", in: UserDictionary.parse("Kubernetes\n")) == nil)
        #expect(Snippets.match("", in: dictionary) == nil)
        #expect(Snippets.match("...", in: dictionary) == nil)
    }

    // MARK: - Placeholders (AC5)

    private let utc = TimeZone(identifier: "UTC")!
    /// 2026-12-10 14:05 UTC.
    private let now = Date(timeIntervalSince1970: 1_796_911_500)

    @Test("AC5: {date} and {time} in the region format, in any case; others stay")
    func fillsPlaceholders() {
        let swiss = Snippets.fill("Seen {date} at {TIME}. {name} {}", now: now,
                                  locale: Locale(identifier: "de_CH"), timeZone: utc)
        #expect(swiss == "Seen 10.12.2026 at 14:05. {name} {}")
        let us = Snippets.fill("{Date}", now: now, locale: Locale(identifier: "en_US"), timeZone: utc)
        #expect(us == "12/10/2026")
        #expect(Snippets.fill("No braces", now: now) == "No braces")
    }

    // MARK: - Routing and paste (AC2, AC10, AC13)

    @Test("AC2, AC13: a dictation that is a trigger pastes the filled text; a voice note stays as said")
    func routes() {
        let withDate = UserDictionary.parse("today => {date}\n")
        #expect(Snippets.paste(for: "Today.", in: withDate, now: now, locale: Locale(identifier: "de_CH"),
                               timeZone: utc) == "10.12.2026")
        #expect(Snippets.paste(for: "Today.", in: withDate, isNote: true) == nil)
        #expect(Snippets.paste(for: "Today is fine.", in: withDate) == nil)
    }

    @Test("A trigger with ß fires in Swiss German, where the dictation is written with ss")
    func swissTrigger() {
        let swissDictionary = UserDictionary.parse("meine Straße => Example Street 1\n")
        let said = TextPostProcessor.process("Meine Straße.", dictionary: swissDictionary, swissSpelling: true)
        #expect(Snippets.paste(for: said, in: swissDictionary, swissSpelling: true) == "Example Street 1")
    }

    @Test("AC2: pasted as written: no capital, no end fit, only the space the text before needs")
    func verbatimFit() {
        #expect(SentenceFit.verbatim("name@example.com", before: .known("Write to")) == " name@example.com")
        #expect(SentenceFit.verbatim("name@example.com", before: .known("Hi. ")) == "name@example.com")
        #expect(SentenceFit.verbatim("Regards.\nAlex", before: .known("")) == "Regards.\nAlex")
        #expect(SentenceFit.verbatim("x", before: .unknown) == "x")
    }

    @Test("AC10: Paste last dictation knows a snippet, also from the history after a restart")
    func pasteLastVerbatim() throws {
        var history = DictationHistory()
        _ = history.add("name@example.com", verbatim: true, at: now, retention: .forever)
        #expect(LastDictation.isVerbatim(memory: nil, memoryVerbatim: false, history: history))
        #expect(!LastDictation.isVerbatim(memory: "spoken", memoryVerbatim: false, history: history))
        _ = history.add("Spoken text.", at: now.addingTimeInterval(1), retention: .forever)
        #expect(!LastDictation.isVerbatim(memory: nil, memoryVerbatim: false, history: history))
        // Other dictations and older files carry no flag.
        let data = try JSONEncoder().encode(DictationHistory.Entry(date: now, text: "x", appName: nil))
        #expect(!String(decoding: data, as: UTF8.self).contains("verbatim"))
        let json = "{\"id\":\"\(UUID().uuidString)\",\"date\":0,\"text\":\"x\"}"
        let old = try JSONDecoder().decode(DictationHistory.Entry.self, from: Data(json.utf8))
        #expect(old.verbatim == nil)
    }
}
