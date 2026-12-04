import Testing
@testable import MurmeliKit

@Suite("Screen words (#37)", .timeLimit(.minutes(1)))
struct ScreenVocabularyTests {

    /// What a spell checker for German, English, French, Italian and Spanish knows, as far as these tests need.
    static let known: Set<String> = [
        "Guten", "Tag", "Frau", "Herr", "Termin", "Zahnarzt", "Rechnung", "Einstellungen", "Strasse", "Straße",
        "Größe", "Hallo", "Team", "Meeting", "Monday", "Please", "The", "Bonjour", "Madame", "Buongiorno",
        "Hola", "Gracias", "settings", "warning", "Settings", "Warning", "für", "café", "più", "también",
        "Siobhan", "Zürich", "Mail", "die", "der", "order", "rhythm", "von", "Firma", "firma", "Frau",
    ]
    static func isKnown(_ word: String) -> Bool { known.contains(word) }

    static func candidates(_ text: String, dictionary: [String] = [], names: Set<String> = [],
                           limit: Int = ScreenVocabulary.limit) -> [String] {
        ScreenVocabulary.candidates(in: text, dictionary: dictionary, isKnownWord: isKnown, names: names, limit: limit)
    }

    @Test("Words split at spaces and punctuation, keeping hyphens, dots and apostrophes between letters")
    func words() {
        #expect(ScreenVocabulary.words(in: "Hans-Peter uses Node.js, O’Brien's (FluidAudio)… ok? it")
                == ["Hans-Peter", "uses", "Node.js", "O’Brien's", "FluidAudio"])
        #expect(ScreenVocabulary.words(in: "end. Next - word") == ["end", "Next", "word"])
    }

    @Test("Names, products and technical terms are taken")
    func special() {
        let text = "Siobhan Nakamura from Quorvex: the iPhone build of Kuriosa runs FluidAudio on GPT4o, says UBS."
        let words = Self.candidates(text, names: ["Siobhan", "Nakamura"])
        for word in ["Nakamura", "Quorvex", "iPhone", "Kuriosa", "FluidAudio", "GPT4o", "UBS", "Siobhan"] {
            #expect(words.contains(word), "\(word) missing in \(words)")
        }
    }

    @Test("German nouns, ordinary words, headings in capitals and accented everyday words are left alone")
    func ordinary() {
        let german = "Guten Tag Frau Oberholzer, der Termin beim Zahnarzt ist verschoben. Die Rechnung kommt."
        #expect(Self.candidates(german) == ["Oberholzer"])
        #expect(Self.candidates("SETTINGS WARNING please für café più también E-Mail").isEmpty)
        #expect(Self.candidates("Bonjour Madame, Buongiorno, Hola y gracias, Meeting on Monday").isEmpty)
    }

    @Test("A tagged name the spell checker knows is taken, nouns and small words next to names are not")
    func taggedNames() {
        let names: Set<String> = ["Siobhan", "Frau", "Von", "Firma", "Oberholzer"]
        let nouns: Set<String> = ["Frau", "Firma", "Termin"]
        let words = ScreenVocabulary.candidates(
            in: "Von: Siobhan. Frau Oberholzer von der Firma Tavolix", isKnownWord: Self.isKnown, names: names,
            isKnownNoun: { nouns.contains($0) })
        #expect(Set(words) == ["Siobhan", "Oberholzer", "Tavolix"], "\(words)")
        let german = ScreenVocabulary.candidates(
            in: "Siobhan", isKnownWord: Self.isKnown, names: ["Siobhan"], isKnownNoun: { _ in true })
        #expect(german.isEmpty, "with German spoken, a known capitalized word could be any noun")
    }

    @Test("Swiss spelling counts as known when the ß form is known")
    func swissSpelling() {
        #expect(Self.candidates("Die Strasse und die Grösse in Wädenswil") == ["Wädenswil"])
    }

    @Test("A capitalized name with accents is taken, an accented lowercase word is not")
    func accents() {
        #expect(Self.candidates("Herr Brönnimann wohnt dort, für immer, café crème") == ["Brönnimann"])
    }

    @Test("Strings shaped like keys, tokens, IBANs or order numbers are never taken")
    func secrets() {
        // Made up and put together here, so secret scanners don't take the test for a leak.
        let token = ["gh", "p_", "16C7e42F292c6912", "E7710c838347Ae178B4a"].joined()
        let text = "sk-proj-AbC9xYz12QwErTy \(token) CH9300762011623852957 "
            + "Order 4711-0815-2233 aB3dE9fG2hJ7 Brrrrkkt Rhythm"
        #expect(Self.candidates(text).isEmpty, "\(Self.candidates(text))")
        #expect(ScreenVocabulary.looksSecret("CH9300762011623852957"))
        #expect(ScreenVocabulary.looksSecret("aB3dE9fG2hJ7"))
        #expect(!ScreenVocabulary.looksSecret("GPT4o"))
        #expect(!ScreenVocabulary.looksSecret("UBS"))
        #expect(!ScreenVocabulary.looksSecret("Schwizgebel"))
    }

    @Test("Each word once, dictionary words left out, special shapes first, then by frequency, at most the limit")
    func ordering() {
        let text = "Tavolix Quorvex Quorvex quorvex Brönnimann iPhone Kuriosa Kuriosa Kuriosa KURIOSA"
        #expect(Self.candidates(text) == ["iPhone", "Kuriosa", "Quorvex", "Tavolix", "Brönnimann"])
        #expect(Self.candidates(text, dictionary: ["kuriosa", "IPHONE"]) == ["Quorvex", "Tavolix", "Brönnimann"])
        #expect(Self.candidates(text, limit: 2) == ["iPhone", "Kuriosa"])
        let many = (1...150).map { "Zorblax\(String(UnicodeScalar(UInt8(65 + $0 % 26))))\($0 % 10)" }.joined(separator: " ")
        #expect(Self.candidates(many).count <= ScreenVocabulary.limit)
    }

    @Test("A screen word never replaces a known word, but corrects a misheard name")
    func keepKnown() {
        let text = "Please Sendr me the report by Fraiday from Quorvex."
        let kept = ScreenVocabulary.keepingKnownWords(
            in: text, replacements: [("Friday.", "Fraiday"), ("Quervex.", "Quorvex"), ("send", "Sendr")],
            screenWords: ["Sendr", "Fraiday", "Quorvex"], isKnownWord: { ["send", "Friday", "Please"].contains($0) })
        #expect(kept == "Please send me the report by Friday from Quorvex.")
    }

    @Test("Dictionary replacements stay, a merged misheard name stays, a word inside another is left alone")
    func keepKnownEdges() {
        let known: (String) -> Bool = { ["Quer", "vex", "Termin", "Termine"].contains($0) }
        #expect(ScreenVocabulary.keepingKnownWords(
            in: "Brönnimann kommt", replacements: [("Brunnimann", "Brönnimann")], screenWords: ["Brönnimann"],
            dictionary: ["Brönnimann"], isKnownWord: { _ in true }) == "Brönnimann kommt")
        #expect(ScreenVocabulary.keepingKnownWords(
            in: "Ein Termyn und Termyns", replacements: [("Termin", "Termyn")], screenWords: ["Termyn"],
            isKnownWord: known) == "Ein Termin und Termyns")
        #expect(ScreenVocabulary.keepingKnownWords(
            in: "an Quorvex", replacements: [("Quer vex", "Quorvex")], screenWords: ["Quorvex"],
            isKnownWord: known) == "an Quer vex", "every heard part is a word: undone")
        #expect(ScreenVocabulary.keepingKnownWords(
            in: "an Quorvex", replacements: [("Quer bex", "Quorvex")], screenWords: ["Quorvex"],
            isKnownWord: known) == "an Quorvex")
        #expect(ScreenVocabulary.keepingKnownWords(
            in: "Quorvex und Quorvex", replacements: [("Quervex", "Quorvex"), ("Quer vex", "Quorvex")],
            screenWords: ["Quorvex"], isKnownWord: known) == "Quorvex und Quer vex",
            "a kept occurrence is skipped for the next replacement by the same word")
    }

    @Test("Times and ordinals with digits never push names out")
    func digitsLast() {
        let calendar = (1...12).map { "\($0)am \($0)pm" }.joined(separator: " ") + " 3rd 2nd Quorvex"
        let words = Self.candidates(calendar, limit: 3)
        #expect(words.first == "Quorvex", "\(words)")
    }

    @Test("Murmeli, password apps and secure text fields are never read")
    func policy() {
        #expect(ScreenTextPolicy.mayRead(bundleID: "com.apple.mail", ownBundleID: "io.github.nolvane.murmeli"))
        #expect(!ScreenTextPolicy.mayRead(bundleID: "io.github.nolvane.murmeli", ownBundleID: "io.github.nolvane.murmeli"))
        #expect(!ScreenTextPolicy.mayRead(bundleID: "com.apple.Passwords", ownBundleID: nil))
        #expect(!ScreenTextPolicy.mayRead(bundleID: "com.1password.1password", ownBundleID: nil))
        #expect(ScreenTextPolicy.isSecure(role: "AXSecureTextField", subrole: nil))
        #expect(ScreenTextPolicy.isSecure(role: "AXTextField", subrole: "AXSecureTextField"))
        #expect(!ScreenTextPolicy.isSecure(role: "AXTextField", subrole: nil))
    }

    @Test("A screen result is used only by the dictation it was made for, and only once it is there")
    func scoped() {
        var slot = DictationScoped<[String]>()
        slot.begin(session: 1)
        #expect(slot.take(session: 1) == nil, "not there yet at the release")

        slot.begin(session: 2)
        slot.deliver(["Old"], session: 1)
        #expect(slot.take(session: 2) == nil, "a result of an earlier dictation is ignored")

        slot.begin(session: 3)
        slot.deliver(["Kuriosa"], session: 3)
        #expect(slot.take(session: 3) == ["Kuriosa"])
        #expect(slot.take(session: 3) == nil, "taken once")

        slot.begin(session: 4)
        slot.clear()
        slot.deliver(["Late"], session: 4)
        #expect(slot.take(session: 4) == nil, "cancelled dictations take nothing")
    }
}
