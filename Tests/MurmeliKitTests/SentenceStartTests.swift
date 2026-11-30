import Foundation
import Testing
@testable import MurmeliKit

@Suite("Capital letter at the start of a sentence", .timeLimit(.minutes(1)))
struct SentenceStartTests {

    @Test("A new sentence starts at the start of a field, after a line break and after . ? ! …",
          arguments: ["", "Hallo. ", "Wirklich? ", "Super!  ", "Na ja… ", "Hallo.", "Erste Zeile\n", "Ende.\n  ",
                      "Er sagte \"ja.\" ", "(So war es.) ", "Fertig.\u{00A0}"])
    func startsSentence(context: String) {
        #expect(SentenceStart.startsSentence(after: .known(context)))
    }

    @Test("Mid-sentence text continues the sentence",
          arguments: ["und ", "Hallo, ", "Wir treffen uns um", "z.B ", "Liste: ", "Hallo"])
    func continuesSentence(context: String) {
        #expect(!SentenceStart.startsSentence(after: .known(context)))
    }

    @Test("When the app doesn't tell, a dictation starts a sentence (decision on #16)")
    func unknownContextStartsSentence() {
        #expect(SentenceStart.startsSentence(after: .unknown))
    }

    @Test("The first letter of a plain lowercase word becomes a capital",
          arguments: [("so wie du es empfiehlst", "So wie du es empfiehlst"), ("über alles", "Über alles"),
                      ("¿qué tal?", "¿Qué tal?"), ("«so» ist es", "«So» ist es"), ("c'est bon", "C'est bon"),
                      ("don't worry", "Don't worry"), ("à bientôt", "À bientôt"), ("so, genau", "So, genau"),
                      ("ok", "Ok")])
    func capitalizes(input: String, expected: String) {
        #expect(SentenceStart.capitalize(input) == expected)
    }

    @Test("Words written their own way stay as they are",
          arguments: ["iPhone ist da", "www.murmeli.ch", "@alex kommt", "3 Äpfel", "eBay", "z.B. so", "e-mail",
                      "So schon gross", "", " ", "#tag"])
    func leavesAlone(text: String) {
        #expect(SentenceStart.capitalize(text) == text)
    }

    @Test("Spacing after a known context follows the character before the cursor")
    func spacingFromContext() {
        #expect(SmartSpacing.needsLeadingSpace(after: .known("Hallo"), text: "Welt"))
        #expect(SmartSpacing.needsLeadingSpace(after: .known("Hallo."), text: "Welt"))
        #expect(!SmartSpacing.needsLeadingSpace(after: .known("Hallo "), text: "Welt"))
        #expect(!SmartSpacing.needsLeadingSpace(after: .known(""), text: "Welt"))
        #expect(!SmartSpacing.needsLeadingSpace(after: .unknown, text: "Welt"))
        #expect(!SmartSpacing.needsLeadingSpace(after: .known("Hallo"), text: ", Welt"))
    }
}

@Suite("Remembering the last paste", .timeLimit(.minutes(1)))
struct LastInsertionTests {

    @Test("Right after a paste into the same app, its last character is the text before the cursor")
    func sameAppAfterPaste() {
        var memory = LastInsertion()
        memory.remember("Soo?", processID: 42)
        #expect(memory.context(for: 42) == .known("?"))
        #expect(SmartSpacing.needsLeadingSpace(after: memory.context(for: 42), text: "Denkst du"))
        #expect(SentenceStart.startsSentence(after: memory.context(for: 42)))
    }

    @Test("Another app, or anything you did since, makes it unknown")
    func forgotten() {
        var memory = LastInsertion()
        memory.remember("Hallo", processID: 42)
        #expect(memory.context(for: 7) == .unknown)
        memory.forget()
        #expect(memory.context(for: 42) == .unknown)
    }

    @Test("Nothing pasted yet is unknown")
    func empty() {
        #expect(LastInsertion().context(for: 42) == .unknown)
        var memory = LastInsertion()
        memory.remember("", processID: 42)
        #expect(memory.context(for: 42) == .unknown)
    }
}
