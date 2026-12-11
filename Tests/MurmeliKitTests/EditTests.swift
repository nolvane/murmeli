import Foundation
import Testing
@testable import MurmeliKit

/// Spoken edit instructions on a selected text, the model test of #101: the prompt, what an instruction names,
/// the check with an instruction and the flow.
struct EditTests {

    @Test("The instruction and the text share the last user turn, so the rules and examples are the saved start")
    func promptShape() throws {
        for language in ["de", "fr", "it", "en"] {
            let prompt = try #require(EditPrompt.chatML(for: "Ein Text.", instruction: "mach das kürzer", language: language))
            let parts = RewritePrompt.split(prompt)
            #expect(parts.dictation.contains("<text>Ein Text.</text>"))
            #expect(parts.dictation.contains("<instruction>mach das kürzer</instruction>"))
            #expect(parts.fixed == EditPrompt.fixedPart(language: language))
            #expect(!parts.fixed.contains("Ein Text."))
            #expect(EditPrompt.examples[language]?.count == 4)
        }
        #expect(EditPrompt.chatML(for: "Hola", instruction: "más corto", language: "es") == nil)
    }

    @Test("The worked examples are in Swiss spelling and plain text")
    func examplesPlain() {
        for example in EditPrompt.examples.values.flatMap({ $0 }) {
            #expect(!example.result.contains("ß"))
            #expect(!example.result.contains("`") && !example.result.contains("**"))
        }
    }

    @Test("The language an instruction asks for, in any of the four languages")
    func target() {
        #expect(EditInstruction.target(of: "übersetz das ins Englische") == "en")
        #expect(EditInstruction.target(of: "traduis-le en anglais") == "en")
        #expect(EditInstruction.target(of: "traduci in inglese") == "en")
        #expect(EditInstruction.target(of: "translate this into German") == "de")
        #expect(EditInstruction.target(of: "traduci in francese") == "fr")
        #expect(EditInstruction.target(of: "übersetze vom Deutschen ins Italienische") == "it")
        #expect(EditInstruction.target(of: "translate into English, keep the German terms") == "en")
        #expect(EditInstruction.target(of: "übersetz das auf Spanisch") == "es")
        // A name that starts like a language, and instructions that name no language.
        #expect(EditInstruction.target(of: "schick es an Frances") == nil)
        #expect(EditInstruction.target(of: "mach das kürzer") == nil)
        #expect(EditInstruction.target(of: "rends-le plus formel") == nil)
        #expect(EditInstruction.target(of: "fix the spelling") == nil)
    }

    private func check(_ original: String, _ result: String, _ instruction: String, language: String = "de",
                       target: String? = nil, known: ((String) -> Bool)? = nil) -> RewriteCheck.Failure? {
        RewriteCheck.failure(original: original, rewritten: result, language: language, target: target,
                             instruction: instruction, isKnownWord: known)
    }

    @Test("A number the instruction names replaces the text's; any other new number is sent back")
    func numbers() {
        let text = "Wir brauchen 14 Stühle für die Sitzung am Montag."
        #expect(check(text, "Wir brauchen 16 Stühle für die Sitzung am Montag.", "ändere die 14 auf 16") == nil)
        #expect(check(text, "Wir brauchen 18 Stühle für die Sitzung am Montag.", "ändere die 14 auf 16") == .numberChanged)
        // Left as it was: no number wrong, so the check lets it through (the report counts the edit as not done).
        #expect(check(text, "Wir brauchen 14 Stühle für die Sitzung am Montag.", "ändere die 14 auf 16") == nil)
        // The old number gone without the new one: sent back.
        #expect(check(text, "Wir brauchen Stühle für die Sitzung am Montag.", "ändere die 14 auf 16") == .numberChanged)
        // A number of the text may go only in place of a new one; a dropped time of day is the time check's (#78).
        let two = "Wir brauchen 14 Stühle um 9 Uhr am Montag."
        #expect(check(two, "Wir brauchen 16 Stühle am Montag.", "ändere die 14 auf 16") == .timeChanged)
        let three = "Wir brauchen 14 Stühle und 3 Tische am Montag."
        #expect(check(three, "Wir brauchen 16 Stühle am Montag.", "ändere die 14 auf 16") == .numberChanged)
        // A number that counts something else need not arrive.
        #expect(check(text, "Wir brauchen 14 Stühle am Montag.", "kürz es auf 2 Sätze") == nil)
        // Without numbers in the instruction the numbers stay exactly.
        #expect(check(text, "Wir brauchen 16 Stühle für die Sitzung am Montag.", "mach das formeller") == .numberChanged)
        #expect(check(text, "Wir benötigen 14 Stühle für die Sitzung am Montag.", "mach das formeller") == nil)
    }

    @Test("A misspelled name the instruction fixes is still the name; a dropped one is sent back")
    func spellingNames() {
        // The spell checker doesn't know the misspelled noun, so it counts as a name.
        let known: (String) -> Bool = { !["termien", "brunnner"].contains($0.lowercased()) }
        let text = "Der Termien mit Frau Brunnner ist am Dienstag."
        #expect(check(text, "Der Termin mit Frau Brunner ist am Dienstag.", "korrigier die Rechtschreibung", known: known) == nil)
        #expect(check(text, "Der Termin ist am Dienstag.", "korrigier die Rechtschreibung", known: known) == .nameMissing)
        // A real name dropped while a common word close to it is in the text: still missing.
        let huber = "Frau Huber kommt über Mittag."
        let knowsAllButHuber: (String) -> Bool = { $0.lowercased() != "huber" }
        #expect(check(huber, "Sie kommt über Mittag.", "mach das kürzer", known: knowsAllButHuber) == .nameMissing)
        // Without an instruction, as always: the fixed spelling is a missing name.
        #expect(RewriteCheck.failure(original: text, rewritten: "Der Termin mit Frau Brunner ist am Dienstag.",
                                     language: "de", isKnownWord: known) == .nameMissing)
    }

    @Test("Edit distance")
    func distance() {
        #expect(RewriteCheck.distance("termien", "termin") == 1)
        #expect(RewriteCheck.distance("kitten", "sitting") == 3)
        #expect(RewriteCheck.distance("", "abc") == 3)
        #expect(RewriteCheck.distance("abc", "abc") == 0)
    }

    @Test("A translation the instruction asks for is checked in the target; Swiss spelling only for German results")
    func flowTarget() async {
        let english = await RewriteFlow.edit("Bitte schick mir den Bericht bis Freitag.", language: "de",
                                             instruction: "übersetz das ins Englische", swissSpelling: true) { _ in
            "Please send me the report by Friday."
        }
        #expect(english == .rewritten("Please send me the report by Friday."))
        // Swiss spelling would write 3'500 for 3.500; an English result keeps what the model wrote.
        let number = await RewriteFlow.edit("Il budget è di 3.500 franchi.", language: "it",
                                            instruction: "traduci in inglese", swissSpelling: true) { _ in
            "The budget is 3.500 francs."
        }
        #expect(number == .rewritten("The budget is 3.500 francs."))
        let german = await RewriteFlow.edit("Please send it, it's great.", language: "en",
                                            instruction: "translate this into German", swissSpelling: true) { _ in
            "Bitte schick es, es ist großartig."
        }
        #expect(german == .rewritten("Bitte schick es, es ist grossartig."))
    }

    @Test("A standing instruction keeps the text's language: a translation it asks for is sent back (#115)")
    func flowKeepsLanguage() async {
        let kept = await RewriteFlow.edit("Kannst du mir bitte die Unterlagen für das Treffen schicken?", language: "de",
                                          instruction: "übersetz das ins Englische", swissSpelling: true,
                                          keepLanguage: true) { _ in
            "Could you please send me the documents for the meeting?"
        }
        #expect(kept == .original(.check(.languageChanged)))
        let asked = await RewriteFlow.edit("Kannst du mir bitte die Unterlagen für das Treffen schicken?", language: "de",
                                           instruction: "übersetz das ins Englische", swissSpelling: true) { _ in
            "Could you please send me the documents for the meeting?"
        }
        #expect(asked == .rewritten("Could you please send me the documents for the meeting?"))
    }

    @Test("A result in another language than asked is sent back; a text too long for the context says so")
    func flowFailures() async {
        let left = await RewriteFlow.edit("Kannst du mir bitte die Unterlagen für das Treffen schicken?", language: "de",
                                          instruction: "mach das formeller", swissSpelling: true) { _ in
            "Could you please send me the documents for the meeting?"
        }
        #expect(left == .original(.check(.languageChanged)))
        let full = await RewriteFlow.edit("Ein Text.", language: "de", instruction: "mach das kürzer",
                                          swissSpelling: true) { _ in throw RewriteFlow.ContextFull() }
        #expect(full == .original(.contextFull))
        struct Other: Error {}
        let failed = await RewriteFlow.edit("Ein Text.", language: "de", instruction: "mach das kürzer",
                                            swissSpelling: true) { _ in throw Other() }
        #expect(failed == .original(.failed))
    }
}
