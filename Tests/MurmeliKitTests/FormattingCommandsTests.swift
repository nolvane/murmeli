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

@Suite("Spoken punctuation (#120)", .timeLimit(.minutes(1)))
struct SpokenPunctuationTests {

    @Test("A sign said between pauses replaces the model's sign around it, as the model wrote it in the measurement")
    func measured() {
        let cases = [
            ("Hallo? Komma, wie geht es dir? Fragezeichen.", "Hallo, wie geht es dir?"),
            ("Das ist super. Ausrufezeichen. Bis morgen. Punkt.", "Das ist super! Bis morgen."),
            ("Folgendes. Doppelpunkt. Brot und Milch.", "Folgendes: Brot und Milch."),
            ("Hello. Comma. How are you? Question mark.", "Hello, how are you?"),
            ("That is great. Exclamation mark. See you tomorrow. Full stop.", "That is great! See you tomorrow."),
            ("Bonjour. Comment vas-tu ? Point d'interrogation.", "Bonjour. Comment vas-tu ?"),
            ("C'est génial ! Point d'exclamation. À demain. Point.", "C'est génial ! À demain."),
            ("Ciao. Virgola? Come stai? Punto interrogativo.", "Ciao, come stai?"),
            ("Fantastico? Punto esclamativo. A domani? Punto.", "Fantastico! A domani."),
            ("Hola, coma, ¿cómo estás? Signo de interrogación.", "Hola, ¿cómo estás?"),
            ("¡Qué bien! Signo de exclamación. Hasta mañana. Punto.", "¡Qué bien! Hasta mañana."),
        ]
        for (model, expected) in cases {
            #expect(FormattingCommands.apply(model) == expected, "\(model)")
        }
    }

    @Test("Never a second sign, and the next word's case follows the sign")
    func oneSign() {
        #expect(FormattingCommands.apply("Kommst du. Fragezeichen.") == "Kommst du?")
        #expect(FormattingCommands.apply("Kommst du? Fragezeichen?") == "Kommst du?")
        #expect(FormattingCommands.apply("Danke, Komma, bis morgen.") == "Danke, bis morgen.")
        #expect(FormattingCommands.apply("Ja. Punkt. das war es.") == "Ja. Das war es.")
        #expect(FormattingCommands.apply("Merci. Virgule. À demain.") == "Merci, à demain.")
        #expect(FormattingCommands.apply("Note this. Colon. Paris and Anna.") == "Note this: Paris and Anna.")
        #expect(FormattingCommands.apply("Vielen Dank. Komma. Sie haben recht.") == "Vielen Dank, Sie haben recht.")
        #expect(FormattingCommands.apply("Thanks. Comma. I agree.") == "Thanks, I agree.")
        #expect(FormattingCommands.apply("Hallo. Komma. Wie geht es dir?") == "Hallo, wie geht es dir?")
        #expect(FormattingCommands.apply("Am Montag. Komma. Brot und Milch kaufen.") == "Am Montag, Brot und Milch kaufen.")
    }

    @Test("Spanish questions and exclamations get their opening sign")
    func spanishOpening() {
        #expect(FormattingCommands.apply("Vienes mañana. Signo de interrogación.") == "¿Vienes mañana?")
        #expect(FormattingCommands.apply("Hola. Qué bien. Signo de exclamación.") == "Hola. ¡Qué bien!")
    }

    @Test("A dictation that is only a spoken sign is that sign")
    func onlySign() {
        #expect(FormattingCommands.apply("Fragezeichen.") == "?")
        #expect(FormattingCommands.apply("Comma.") == ",")
    }

    @Test("Sentences about the word, decimals, versions, times and file names stay as said")
    func mustKeep() {
        let unchanged = [
            "Das Komma im Satz ist falsch.",
            "Es sind drei Komma fünf Prozent.",
            "Wir treffen uns um Punkt 8.",
            "Punkt 8 Uhr geht es los.",
            "Wir nutzen Python drei Punkt neun.",
            "Click the question mark icon.",
            "It took a period of time.",
            "The period ends on Friday.",
            "Il y a trois virgule cinq pour cent.",
            "C'est le point important.",
            "Le point de départ est à Lyon.",
            "Il punto è che non ho tempo.",
            "Apri utils punto py.",
            "Abre package punto json.",
            "Estuvo en coma dos días.",
            "Son tres coma cinco por ciento.",
            "Open main dot ts.",
            "Punto e basta.",
            "Punkt, Punkt, Komma, Strich.",
            "Die Zeichen sind: Komma, Punkt und Strich.",
            "It affects the intestine, colon, and rectum.",
            "Point, set, match.",
            "Öffne config. Punkt. Yaml.",
            "Öffne settings. Punkt. Ini.",
        ]
        for text in unchanged {
            #expect(FormattingCommands.apply(text) == text, "\(text)")
        }
    }

    @Test("Runs in the clean-up, with the breaks")
    func inPipeline() {
        #expect(TextPostProcessor.process("Hallo? Komma, wie geht es dir? Fragezeichen. Neuer Absatz. Tschüss.",
                                          dictionary: .empty) == "Hallo, wie geht es dir?\n\nTschüss.")
    }
}
