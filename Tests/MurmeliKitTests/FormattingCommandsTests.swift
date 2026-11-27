import Testing
@testable import MurmeliKit

@Suite("Spoken line and paragraph breaks", .timeLimit(.minutes(1)))
struct FormattingCommandsTests {

    @Test("A command said on its own becomes a break, and the next sentence starts with a capital")
    func commands() {
        #expect(FormattingCommands.apply("Danke für alles. Neuer Absatz. Bis morgen.") == "Danke für alles.\n\nBis morgen.")
        #expect(FormattingCommands.apply("Hallo zusammen, neue Zeile, wie geht es?") == "Hallo zusammen\nWie geht es?")
        #expect(FormattingCommands.apply("Thanks. New paragraph. See you tomorrow.") == "Thanks.\n\nSee you tomorrow.")
        #expect(FormattingCommands.apply("Merci. Nouveau paragraphe. À demain.") == "Merci.\n\nÀ demain.")
        #expect(FormattingCommands.apply("Grazie. A capo. A domani.") == "Grazie.\nA domani.")
        #expect(FormattingCommands.apply("Gracias. Nuevo párrafo. Hasta mañana.") == "Gracias.\n\nHasta mañana.")
        #expect(FormattingCommands.apply("Liebe Grüsse. Neue Zeile.") == "Liebe Grüsse.\n")
    }

    @Test("The same words inside a sentence stay text")
    func notCommands() {
        let unchanged = [
            "Ich habe die neue Zeile in der Tabelle markiert.",
            "Der neue Absatz im Vertrag ist unklar.",
            "We need a new line of products.",
            "Sono andato a capo del progetto.",
        ]
        for text in unchanged {
            #expect(FormattingCommands.apply(text) == text)
        }
    }

    @Test("Runs as part of the clean-up")
    func inPipeline() {
        #expect(TextPostProcessor.process("Danke. Neuer Absatz. Tschüss.", dictionary: .empty) == "Danke.\n\nTschüss.")
    }
}
