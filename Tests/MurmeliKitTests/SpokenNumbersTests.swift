import Testing
@testable import MurmeliKit

@Suite("Numbers said in words, for the developer style (#80)")
struct SpokenNumbersTests {

    @Test("Versions said in words are found in every language")
    func versions() {
        #expect(SpokenNumbers.values(in: "Läuft es mit Swift sechs oder Swift fünf Punkt zehn?", language: "de")
                == ["6": 1, "5.10": 1])
        #expect(SpokenNumbers.values(in: "Est-ce qu'on passe à PHP huit point trois ?", language: "fr") == ["8.3": 1])
        #expect(SpokenNumbers.values(in: "Sai se usa ancora Python tre punto nove?", language: "it") == ["3.9": 1])
        #expect(SpokenNumbers.values(in: "Do we support node eighteen or node twenty?", language: "en")
                == ["18": 1, "20": 1])
    }

    @Test("Compound numbers")
    func compounds() {
        #expect(SpokenNumbers.values(in: "Java einundzwanzig", language: "de") == ["21": 1])
        #expect(SpokenNumbers.values(in: "Java vingt et un", language: "fr") == ["21": 1])
        #expect(SpokenNumbers.values(in: "Java dix-sept", language: "fr") == ["17": 1])
        #expect(SpokenNumbers.values(in: "Java ventuno e ventotto", language: "it") == ["21": 1, "28": 1])
        #expect(SpokenNumbers.values(in: "Ruby three point one", language: "en") == ["3.1": 1])
        #expect(SpokenNumbers.values(in: "twenty one pilots", language: "en") == ["21": 1])
        // Punctuation ends a number, and "ten fifteen" is two numbers outside French.
        #expect(SpokenNumbers.values(in: "Node twenty, one more thing", language: "en") == ["20": 1])
        #expect(SpokenNumbers.values(in: "macOS ten fifteen", language: "en") == ["10": 1, "15": 1])
    }

    @Test("A time and an article are no plain number")
    func timesAndArticles() {
        #expect(SpokenNumbers.values(in: "Ich bin gegen halb zehn da.", language: "de").isEmpty)
        #expect(SpokenNumbers.values(in: "at half ten", language: "en").isEmpty)
        #expect(SpokenNumbers.values(in: "Ein Bug und eine Frage", language: "de").isEmpty)
        #expect(SpokenNumbers.values(in: "one more thing", language: "en").isEmpty)
    }

    @Test("The check takes a version written as digits only in the developer style")
    func check() {
        let original = "Läuft das Projekt schon mit Swift sechs oder brauchen wir noch Swift fünf Punkt zehn?"
        let result = "Läuft das Projekt schon mit Swift 6 oder brauchen wir noch Swift 5.10?"
        #expect(RewriteCheck.failure(original: original, rewritten: result, language: "de") == .numberChanged)
        #expect(RewriteCheck.failure(original: original, rewritten: result, language: "de", spokenNumbers: true) == nil)
    }

    @Test("A spoken time written as another hour is still sent back")
    func timeStaysChecked() {
        let original = "Fangt ruhig schon ohne mich an, ich bin gegen halb zehn da."
        for wrong in ["Fangt ruhig schon ohne mich an, ich bin gegen 10 da.",
                      "Fangt ruhig schon ohne mich an, ich bin gegen 10:30 da."] {
            #expect(RewriteCheck.failure(original: original, rewritten: wrong, language: "de", spokenNumbers: true)
                    == .numberChanged)
        }
    }

    @Test("A number that is neither dictated nor said in words, or a dropped one, is still sent back")
    func otherNumbers() {
        #expect(RewriteCheck.failure(original: "Run it on node eighteen.", rewritten: "Run it on Node 20.",
                                     language: "en", spokenNumbers: true) == .numberChanged)
        #expect(RewriteCheck.failure(original: "Order 40 pieces of Swift six.", rewritten: "Order pieces of Swift 6.",
                                     language: "en", spokenNumbers: true) == .numberChanged)
        #expect(RewriteCheck.failure(original: "Order 40 pieces for Swift six.", rewritten: "Order 40 pieces for Swift 6.",
                                     language: "en", spokenNumbers: true) == nil)
        // The digit takes the word's place: a word that stays licenses no digit elsewhere.
        #expect(RewriteCheck.failure(original: "zwei Server mit Swift sechs", rewritten: "6 Server mit Swift sechs",
                                     language: "de", spokenNumbers: true) == .numberChanged)
    }
}
