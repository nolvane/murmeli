import Foundation
import Testing
@testable import MurmeliKit

@Suite("Spoken languages", .timeLimit(.minutes(1)))
struct SpokenLanguagesTests {

    /// The menu's list as the pane built it before #59: names looked up again in every comparison.
    private func oldAddable(chosen: [String], name: (String) -> String) -> [String] {
        let bases = Set(chosen.map(SpeechLanguages.baseCode))
        return SpeechLanguages.all
            .filter { $0 != SpeechLanguages.swissGerman && !bases.contains(SpeechLanguages.baseCode($0)) }
            .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }

    @Test("\"Add language\" lists the same languages in the same order, each name looked up once (#59)")
    func addable() {
        for identifier in ["en", "de", "fr", "it", "es"] {
            let locale = Locale(identifier: identifier)
            var lookups = 0
            let name: (String) -> String = { code in
                lookups += 1
                return locale.localizedString(forIdentifier: code) ?? code
            }
            for chosen in [[], ["de-CH"], ["de", "en", "fr"], ["it", "es", "ru"]] {
                let expected = oldAddable(chosen: chosen, name: { locale.localizedString(forIdentifier: $0) ?? $0 })
                lookups = 0
                let list = SpeechLanguages.addable(chosen: chosen, name: name)
                #expect(list.map(\.code) == expected, "\(identifier) \(chosen)")
                #expect(lookups == expected.count)
                #expect(list.filter { SpeechLanguages.baseCode($0.code) == "de" }.count == (chosen.contains { $0.hasPrefix("de") } ? 0 : 1))
            }
        }
        #expect(SpeechLanguages.addable(chosen: SpeechLanguages.all, name: { $0 }).isEmpty)
    }


    @Test("Swiss spelling writes ss for ß and an apostrophe between thousands")
    func swissSpelling() {
        #expect(SwissSpelling.apply("Das ist ein großer Spaß.") == "Das ist ein grosser Spass.")
        #expect(SwissSpelling.apply("GROẞ") == "GROSS")
        #expect(SwissSpelling.apply("Es kostet 30.000 Franken, nicht 1.250.000.") ==
                "Es kostet 30'000 Franken, nicht 1'250'000.")
        #expect(SwissSpelling.apply("Total 1.500,50 Euro") == "Total 1'500,50 Euro")
    }

    @Test("Swiss spelling leaves dates, times, versions and plain numbers alone")
    func swissSpellingKeeps() {
        let unchanged = [
            "Am 12.12.2026 um 10.30 Uhr", "Version 1.2.3", "Im Jahr 2026", "Die IP ist 192.168.1.1",
            "3.5 Prozent", "Schon 30'000 Leute",
        ]
        for text in unchanged {
            #expect(SwissSpelling.apply(text) == text)
        }
    }

    @Test("Swiss German counts as German, and the alphabet is shared only when all languages use it")
    func codesAndScripts() {
        #expect(SpeechLanguages.baseCode("de-CH") == "de")
        #expect(SpeechLanguages.commonScript(of: ["de-CH", "en", "fr"]) == .latin)
        #expect(SpeechLanguages.commonScript(of: ["ru", "uk"]) == .cyrillic)
        #expect(SpeechLanguages.commonScript(of: ["de", "ru"]) == nil)
        #expect(SpeechLanguages.commonScript(of: []) == nil)
        #expect(SpeechLanguages.all.count == 26)
    }

    @Test("The first choice follows macOS, with German as Swiss German in Switzerland")
    func defaults() {
        #expect(SpeechLanguages.defaults(preferredLanguages: ["de-CH", "en-CH"], regionCode: "CH") == ["de-CH", "en"])
        #expect(SpeechLanguages.defaults(preferredLanguages: ["de", "en"], regionCode: "CH") == ["de-CH", "en"])
        #expect(SpeechLanguages.defaults(preferredLanguages: ["de-DE", "en-US"], regionCode: "DE") == ["de", "en"])
        #expect(SpeechLanguages.defaults(preferredLanguages: ["ja-JP", "en-GB", "en-US"], regionCode: "JP") == ["en"])
        #expect(SpeechLanguages.defaults(preferredLanguages: ["zh-Hans"], regionCode: "CN").isEmpty)
    }

    @Test("Usage remembers the most used language among the ones you speak")
    func usage() {
        var usage = LanguageUsage()
        for _ in 0..<5 { usage.record("de-CH") }
        for _ in 0..<2 { usage.record("en") }
        usage.record("fr")
        #expect(usage.counts["de"] == 5)
        #expect(usage.mostUsed() == "de")
        #expect(usage.mostUsed(among: ["en", "fr"]) == "en")
        #expect(usage.shares(among: ["de", "en"])["en"] == 2.0 / 7.0)
        #expect(LanguageUsage().mostUsed() == nil)
    }

    @Test("A single word is taken as your most used language")
    func shortText() {
        var usage = LanguageUsage()
        for _ in 0..<10 { usage.record("de") }
        usage.record("fr")
        let result = LanguageGuess.detect("Merci", among: ["de-CH", "fr", "en"], usage: usage)
        #expect(result == .init(language: "de", fromText: false))
    }

    @Test("Longer text decides by itself, limited to your languages")
    func longText() {
        var usage = LanguageUsage()
        for _ in 0..<10 { usage.record("de") }
        let english = LanguageGuess.detect(
            "Could you please send me the slides before the meeting tomorrow?", among: ["de-CH", "en"], usage: usage)
        #expect(english == .init(language: "en", fromText: true))
        let german = LanguageGuess.detect(
            "Kannst du mir bitte die Folien vor dem Meeting morgen schicken?", among: ["de-CH", "en"], usage: usage)
        #expect(german == .init(language: "de", fromText: true))
    }

    @Test("With only one language there is nothing to guess")
    func oneLanguage() {
        let result = LanguageGuess.detect("Bonjour à tous", among: ["de-CH"], usage: LanguageUsage())
        #expect(result == .init(language: "de", fromText: false))
    }

    @Test("Context for short dictations: your only language, or one that clearly dominates")
    func context() {
        #expect(SpeechContext.language(among: ["de-CH"], usage: LanguageUsage()) == "de")
        #expect(SpeechContext.language(among: ["de-CH", "en"], usage: LanguageUsage()) == nil)
        #expect(SpeechContext.language(among: ["de-CH", "en"], usage: LanguageUsage(counts: ["de": 8, "en": 1])) == nil)
        #expect(SpeechContext.language(among: ["de-CH", "en"], usage: LanguageUsage(counts: ["de": 12, "en": 4])) == "de")
        #expect(SpeechContext.language(among: ["de-CH", "en"], usage: LanguageUsage(counts: ["de": 6, "en": 6])) == nil)
        #expect(SpeechContext.language(among: [], usage: LanguageUsage(counts: ["fr": 20, "de": 2])) == "fr")
        #expect(SpeechContext.language(among: ["de", "en"], usage: LanguageUsage(counts: ["fr": 30, "de": 3, "en": 5])) == nil)
    }

    /// #114, D-88: a short clip is tried without the context sentence only when English is among your languages and
    /// the context is another one; the plain result is kept from three words on, so "Ja" alone still gets the sentence.
    @Test func plainFirstOnlyWithEnglishBesideAnotherContext() {
        #expect(SpeechContext.plainFirst(among: ["de-CH", "en"], context: "de"))
        #expect(SpeechContext.plainFirst(among: ["de", "en-GB"], context: "de"))
        #expect(!SpeechContext.plainFirst(among: ["de-CH"], context: "de"))
        #expect(!SpeechContext.plainFirst(among: ["de-CH", "fr"], context: "de"))
        #expect(!SpeechContext.plainFirst(among: ["de-CH", "en"], context: nil))
        #expect(!SpeechContext.plainFirst(among: ["de-CH", "en"], context: "en"))
    }

    @Test func plainResultKeptFromThreeWords() {
        #expect(SpeechContext.keepsPlain("History als File."))
        #expect(SpeechContext.keepsPlain("Schick mir das File"))
        #expect(!SpeechContext.keepsPlain("Yeah."))
        #expect(!SpeechContext.keepsPlain("Guten Morgen."))
        #expect(!SpeechContext.keepsPlain("Ja, genau"))
        #expect(!SpeechContext.keepsPlain(""))
        #expect(!SpeechContext.keepsPlain("Ja . ."))
    }

    @Test("An IP address is no number with thousands (#279)")
    func ipAddress() {
        #expect(SwissSpelling.apply("Der Server ist 192.168.100.200.") == "Der Server ist 192.168.100.200.")
        #expect(SwissSpelling.apply("Es sind 1.234.567.890 Franken.") == "Es sind 1'234'567'890 Franken.")
        #expect(SwissSpelling.apply("Es sind 1.250.000.000 Franken.") == "Es sind 1'250'000'000 Franken.")
        #expect(SwissSpelling.apply("Port 10.100.200.150:8080 und 192.168.100.200/24") == "Port 10.100.200.150:8080 und 192.168.100.200/24")
        #expect(SwissSpelling.apply("Es sind 30.000 Franken.") == "Es sind 30'000 Franken.")
    }
}
