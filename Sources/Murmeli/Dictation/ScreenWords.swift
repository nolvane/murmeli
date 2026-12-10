import AppKit
import MurmeliKit
import NaturalLanguage

/// The special words of a text for one dictation (#37, D-27): `ScreenVocabulary` with macOS's spell
/// checker and name tagger. Runs on one background queue; nothing it sees is kept or logged.
enum ScreenWords {

    /// The spell checker is used from this one queue only.
    static let queue = DispatchQueue(label: "Murmeli.ScreenWords", qos: .userInitiated)

    /// Spell-checker languages for the spoken languages (on `queue`, like every spell-checker call): their base language (`de-CH` → `de`), all five
    /// app languages when any language is allowed, always with English.
    static func spellLanguages(for spoken: [String]) -> [String] {
        let available = Set(NSSpellChecker.shared.availableLanguages)
        let bases = spoken.isEmpty ? ["de", "en", "fr", "it", "es"]
            : spoken.map { String($0.split(separator: "-").first ?? Substring($0)) } + ["en"]
        var seen = Set<String>()
        return bases.filter { available.contains($0) && seen.insert($0).inserted }
    }

    /// The boost words of the focused window's text, then those of the other windows on screen that fit
    /// (#104: the focused window ranks first). Blocks; call it on `queue`.
    static func candidates(in text: String, others: String, spokenLanguages: [String],
                           dictionary: [String]) -> [String] {
        let focused = candidates(in: text, spokenLanguages: spokenLanguages, dictionary: dictionary)
        guard !others.isEmpty, focused.count < ScreenVocabulary.limit else { return focused }
        let rest = candidates(in: others, spokenLanguages: spokenLanguages, dictionary: dictionary + focused)
        return ScreenVocabulary.combined(focused: focused, others: rest)
    }

    /// The boost words of `text`. Blocks; call it on `queue`.
    static func candidates(in text: String, spokenLanguages: [String], dictionary: [String]) -> [String] {
        let languages = spellLanguages(for: spokenLanguages)
        // German writes its nouns with a capital, so a known capitalized word can be an ordinary noun.
        let nounLanguages = languages.filter { $0 == "de" }
        let checker = NSSpellChecker.shared
        let names = taggedNames(in: text)
        return ScreenVocabulary.candidates(in: text, dictionary: dictionary, isKnownWord: { word in
            languages.contains { language in
                checker.checkSpelling(of: word, startingAt: 0, language: language, wrap: false,
                                      inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
            }
        }, names: names, isKnownNoun: { word in
            nounLanguages.contains { language in
                checker.checkSpelling(of: word, startingAt: 0, language: language, wrap: false,
                                      inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
            }
        })
    }

    /// Whether the spell checker knows a word in one of the spoken languages, for undoing a screen word that
    /// replaced a known word. Runs on `queue`, which is idle by then: a screen booster exists only once its
    /// own block there has finished (after any earlier one), and no new dictation starts while one is
    /// transcribed.
    static func knownWordCheck(spokenLanguages: [String]) -> @Sendable (String) -> Bool {
        return { word in
            queue.sync {
                spellLanguages(for: spokenLanguages).contains { language in
                    NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: language, wrap: false,
                                                        inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
                }
            }
        }
    }

    /// Words tagged as part of a person, place or organization name.
    static func taggedNames(in text: String) -> Set<String> {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        var names = Set<String>()
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            if let tag, [.personalName, .placeName, .organizationName].contains(tag) {
                names.formUnion(ScreenVocabulary.words(in: String(text[range])))
            }
            return true
        }
        return names
    }
}
