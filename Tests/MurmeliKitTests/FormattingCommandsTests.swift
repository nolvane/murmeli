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

@Suite("Numbered lists (#120)", .timeLimit(.minutes(1)))
struct NumberedListTests {

    @Test("The start phrase, then ordinals, as the model wrote them in the measurement")
    func measured() {
        let cases = [
            ("Nummerierte Liste: 1. Brot, zweitens Milch, drittens Käse.", "1. Brot\n2. Milch\n3. Käse"),
            ("Numbered list. First bread. Second milk. Third cheese.", "1. Bread\n2. Milk\n3. Cheese"),
            ("Liste numérotée, premièrement le pain, deuxièmement du lait.", "1. Le pain\n2. Du lait"),
            ("Elenco numerato. Primo pane, secondo latte.", "1. Pane\n2. Latte"),
            ("Lista numerada. Primero pan. Segundo leche.", "1. Pan\n2. Leche"),
        ]
        for (model, expected) in cases {
            #expect(FormattingCommands.apply(model) == expected, "\(model)")
        }
    }

    @Test("Text before the list stays, a paragraph break ends it, ten items and one item")
    func around() {
        #expect(FormattingCommands.apply("Bitte kaufen. Nummerierte Liste. Erstens Brot. Zweitens Milch. Neuer Absatz. Danke.")
                == "Bitte kaufen.\n1. Brot\n2. Milch\n\nDanke.")
        #expect(FormattingCommands.apply("Numbered list. First bread.") == "1. Bread")
        #expect(FormattingCommands.apply("Nummerierte Liste. Erstens Anruf. Zweitens Lieferung bis Freitag, 12. Juni.")
                == "1. Anruf\n2. Lieferung bis Freitag, 12. Juni")
        #expect(FormattingCommands.apply("Numbered list. First iPhone. Second charger.") == "1. iPhone\n2. Charger")
        let ten = "Numbered list. First a. Second b. Third c. Fourth d. Fifth e. Sixth f. Seventh g. Eighth h. Ninth i. Tenth j."
        #expect(FormattingCommands.apply(ten).split(separator: "\n").last == "10. J")
    }

    @Test("Ordinals without the start phrase, or the phrase in a sentence, stay a sentence")
    func mustKeep() {
        let unchanged = [
            "Erstens habe ich keine Zeit, zweitens keine Lust.",
            "First, we eat. Second, we sleep.",
            "Die nummerierte Liste ist zu lang.",
            "Secondo me, è giusto.",
            "Nummerierte Liste. Das war alles.",
        ]
        for text in unchanged {
            #expect(FormattingCommands.apply(text) == text, "\(text)")
        }
    }

    @Test("A sign word that is an ordinary word stays (#278)", arguments: [
        "We tested the skin, colon, liver and lungs.",
        "They removed the colon, liver, and spleen.",
        "Siéntese, por favor. Coma, por favor.",
    ])
    func ordinaryWords(input: String) {
        #expect(FormattingCommands.apply(input) == input)
    }

    @Test("A colon said between commas before a list still works, and secondo me is no list number (#278)")
    func colonAndSecondo() {
        #expect(FormattingCommands.apply("I need three things, colon, milk, eggs and bread.")
            == "I need three things: milk, eggs and bread.")
        #expect(FormattingCommands.apply("Elenco numerato: primo, comprare il latte, secondo me serve anche il pane, terzo, le uova.")
            == "1. Comprare il latte, secondo me serve anche il pane\n2. Le uova")
        #expect(FormattingCommands.apply("Elenco numerato: primo, comprare il latte, secondo, il pane.")
            == "1. Comprare il latte\n2. Il pane")
    }
}
