import Testing
@testable import MurmeliKit

@Suite("Fillers and self-corrections", .timeLimit(.minutes(1)))
struct DisfluenciesTests {

    private func clean(_ text: String) -> String { Disfluencies.clean(text) }

    // MARK: - Words that were meant (#278, D-141)

    @Test("An apology or an explanation between two clauses deletes nothing", arguments: [
        "Leider kann ich nicht kommen, sorry, ich bin krank.",
        "Today I can't come, sorry, I am ill.",
        "Demain je ne viens pas, pardon, je suis malade.",
        "Domani la riunione salta, scusa, la spostiamo a giovedì.",
        "Hoy no puedo ir, perdón, no puedo salir.",
        "Wir nehmen das Auto, sorry, das Velo ist kaputt.",
        "Wir nehmen das Auto, sorry, das ist kaputt.",
        "Heute komme ich später, sorry, ich bin krank.",
        "Hast du den Schlüssel, nein, den habe ich.",
        "Das kann ich dir nicht sagen, warte, ich frage kurz nach.",
        "We take the car, wait, the bike is broken.",
        "Morgen habe ich keine Zeit, nein, ich habe Schule.",
        "Heute kommt sie nicht, nein, sie ist krank.",
        "Leider fällt der Termin aus, sorry, der Kunde ist krank.",
        "Leider streikt die Bahn, sorry, die Strasse ist zu.",
        "Morgen fahre ich nach Bern, nein, ich bleibe.",
        "She is in the ER.",
    ])
    func keepsClauses(input: String) {
        #expect(clean(input) == input)
    }

    @Test("A short correction after an apology still replaces the mistake", arguments: [
        ("Wir treffen uns um drei, sorry, um vier.", "Wir treffen uns um vier."),
        ("Wir treffen uns um 15, sorry, um 16 Uhr am Bahnhof.", "Wir treffen uns um 16 Uhr am Bahnhof."),
        ("Wir nehmen das Auto, sorry, das Velo.", "Wir nehmen das Velo."),
        ("Let's meet at three, wait, at four.", "Let's meet at four."),
        ("Ich will keinen Kaffee, nein, keinen Tee.", "Ich will keinen Tee."),
        ("Nos vemos el lunes, perdón, el martes.", "Nos vemos el martes."),
        ("Schick es an Peter, sorry, Paul.", "Schick es an Paul."),
        ("Wir treffen uns um 3, nein, warte, um 4 Uhr.", "Wir treffen uns um 4 Uhr."),
        ("Er hat gesagt, dass er kommt, nein, dass er nicht kommt.", "Er hat gesagt, dass er nicht kommt."),
        ("Könnt ihr ihr ihr helfen?", "Könnt ihr helfen?"),
        ("On se voit à midi, pardon, à deux heures.", "On se voit à deux heures."),
        ("Das Treffen ist am Montag, nein, am Dienstag ist es besser.", "Das Treffen ist am Dienstag ist es besser."),
    ])
    func shortCorrectionAfterApology(input: String, expected: String) {
        #expect(clean(input) == expected)
    }

    @Test("German um of a separable verb stays before a comma", arguments: [
        "Wir ziehen im März um, weil die Wohnung zu klein ist.",
        "Stell den Termin bitte um, wenn es dir nicht passt.",
        "Dreh um, wenn du die Kirche siehst.",
        "Er drehte sich um, sah mich und lachte.",
    ])
    func keepsSeparableUm(input: String) {
        #expect(clean(input) == input)
    }

    @Test("Units and words that look like a hum stay", arguments: [
        "Das Brett ist 18 mm dick.",
        "Die Schraube ist 18 mm, nicht 20 mm, lang.",
        "The board is 18 mm thick.",
        "La planche fait 18 mm d'épaisseur.",
        "Bitte alle Masse in mm, nicht in cm, angeben.",
        "Die Wanderung hat 800 hm und dauert 4 Stunden.",
        "Die Pferde brauchen Heu.",
        "Stroh, Heu, Hafer und Wasser sind da.",
        "M. Dupont viendra demain.",
        "Bonjour. M. Dupont viendra demain.",
        "Welche Grösse? M.",
    ])
    func keepsUnitsAndWords(input: String) {
        #expect(clean(input) == input)
    }

    @Test("Hums between pauses still go", arguments: [
        ("Ich glaube, hm, das geht.", "Ich glaube das geht."),
        ("Hm, das geht.", "Das geht."),
        ("Mm, das geht.", "Das geht."),
        ("Das geht, hm.", "Das geht."),
        ("Je crois que, heu, ça va.", "Je crois que ça va."),
        ("Das ist hmm schwierig.", "Das ist schwierig."),
    ])
    func humsBetweenPauses(input: String, expected: String) {
        #expect(clean(input) == expected)
    }

    @Test("Doubled words that are right stay", arguments: [
        "Könnt ihr ihr helfen?",
        "Ich komme ab und zu zu spät.",
        "Je n'aime pas ton ton.",
        "L'image est belle mais son son est mauvais.",
        "If you need it it is in the drawer.",
    ])
    func keepsRealDoubles(input: String) {
        #expect(clean(input) == input)
    }

    // MARK: - Fillers

    @Test("A filler at the start goes, and the next word is capitalised", arguments: [
        ("Ähm, ich wollte fragen.", "Ich wollte fragen."),
        ("Äh ich wollte fragen.", "Ich wollte fragen."),
        ("Uh, I think so.", "I think so."),
        ("Euh, je pense que oui.", "Je pense que oui."),
        ("Ehm, vorrei un caffè.", "Vorrei un caffè."),
        ("Hmm, ich bin mir nicht sicher.", "Ich bin mir nicht sicher."),
        ("Das passt. Ähm, wann kommst du?", "Das passt. Wann kommst du?"),
    ])
    func fillerAtStart(input: String, expected: String) {
        #expect(clean(input) == expected)
    }

    @Test("A filler in the middle goes with its commas", arguments: [
        ("Ich wollte, äh, fragen.", "Ich wollte fragen."),
        ("I think, uh, we should go.", "I think we should go."),
        ("Je pense que, euh, on peut commencer.", "Je pense que on peut commencer."),
        ("Wir können ähm morgen telefonieren.", "Wir können morgen telefonieren."),
        ("Das ist, ähhm, schwierig.", "Das ist schwierig."),
    ])
    func fillerInMiddle(input: String, expected: String) {
        #expect(clean(input) == expected)
    }

    @Test("A comma that belongs there stays: after an opening word and before a subordinate clause", arguments: [
        ("Ja, äh, das stimmt.", "Ja, das stimmt."),
        ("Ich wollte fragen, äh, ob du Zeit hast.", "Ich wollte fragen, ob du Zeit hast."),
        ("Okay, ähm, dann machen wir das so.", "Okay, dann machen wir das so."),
    ])
    func keepsNeededComma(input: String, expected: String) {
        #expect(clean(input) == expected)
    }

    @Test("A filler at the end of a sentence leaves the period on the word before")
    func fillerAtEnd() {
        #expect(clean("Das war's, äh.") == "Das war's.")
        #expect(clean("Kommst du mit, ähm?") == "Kommst du mit?")
    }

    @Test("A dictation that is only a filler or a hum becomes empty", arguments: [
        "M.", "M", "Mm.", "Mmm", "Hm.", "Hmm?", "Ähm.", "Äh, ähm.", "Uh.", "Euh...", "Um.", "Mh.",
    ])
    func onlyFiller(input: String) {
        #expect(clean(input) == "")
    }

    @Test("A hummed M only counts at the start of a sentence")
    func humOnlyAtStart() {
        #expect(clean("M, ich glaube schon.") == "Ich glaube schon.")
        #expect(clean("Ich nehme Grösse M.") == "Ich nehme Grösse M.")
        #expect(clean("Das T-Shirt in M, bitte.") == "Das T-Shirt in M, bitte.")
    }

    @Test("Words that are fillers in one language but real words in another stay", arguments: [
        "Wir treffen uns um 3 Uhr.",
        "Er kommt morgen.",
        "Das ist eh egal.",
        "Er, der immer pünktlich ist, kam zu spät.",
        "Ah, jetzt verstehe ich.",
        "Mhm, das passt.",
    ])
    func keepsRealWords(input: String) {
        #expect(clean(input) == input)
    }

    @Test("English um and er are fillers in English text")
    func englishOnlyFillers() {
        #expect(clean("I was um thinking about it.") == "I was thinking about it.")
        #expect(clean("So er, what do we do now?") == "So what do we do now?")
        #expect(clean("Um, ich wollte fragen.") == "Ich wollte fragen.")
    }

    // MARK: - Self-corrections

    @Test("A correction that repeats the first word replaces the mistake", arguments: [
        ("Wir treffen uns um 3, nein, um 4 Uhr.", "Wir treffen uns um 4 Uhr."),
        ("Send it to John, I mean, to Mary.", "Send it to Mary."),
        ("Ich hätte gerne einen Kaffee, nein, einen Tee.", "Ich hätte gerne einen Tee."),
        ("Er hat gesagt, dass er kommt, nein, dass er nicht kommt.", "Er hat gesagt, dass er nicht kommt."),
        ("I'll take the red one, actually, the blue one.", "I'll take the blue one."),
        ("On se voit à midi, non, à deux heures.", "On se voit à deux heures."),
        ("Ci vediamo alle tre, anzi, alle quattro.", "Ci vediamo alle quattro."),
        ("Nos vemos el lunes, perdón, el martes.", "Nos vemos el martes."),
        ("Wir treffen uns um 3, nein, warte, um 4 Uhr.", "Wir treffen uns um 4 Uhr."),
    ])
    func retracing(input: String, expected: String) {
        #expect(clean(input) == expected)
    }

    @Test("A correction in its own short sentence fixes the end of the previous one")
    func acrossSentences() {
        #expect(clean("We should meet at three. No wait, at four.") == "We should meet at four.")
        #expect(clean("We should meet at three. No, wait, at four.") == "We should meet at four.")
        #expect(clean("Treffen wir uns am Montag. Nein, Dienstag.") == "Treffen wir uns am Dienstag.")
    }

    @Test("One number or one name replaces another")
    func singleWord() {
        #expect(clean("Wir treffen uns um 3, nein, 4 Uhr.") == "Wir treffen uns um 4 Uhr.")
        #expect(clean("Ich komme am Montag, nein, Dienstag.") == "Ich komme am Dienstag.")
        #expect(clean("Schick es an Peter, sorry, Paul.") == "Schick es an Paul.")
    }

    @Test("Fillers and corrections together")
    func combined() {
        #expect(clean("Ähm, wir treffen uns um 3, äh, nein, um 4 Uhr.") == "Wir treffen uns um 4 Uhr.")
        #expect(clean("Wir treffen uns um 3, nein, äh, um 4 Uhr.") == "Wir treffen uns um 4 Uhr.")
        #expect(clean("Wir treffen uns um 3 äh nein, um 4 Uhr.") == "Wir treffen uns um 4 Uhr.")
    }

    @Test("Sentences that only look like corrections stay as they are", arguments: [
        // Explanations, not corrections: the repeated word starts the sentence.
        "The plan is fine, I mean, the budget is tight.",
        "Das ist teuer. Ich meine, das ist wirklich teuer.",
        "Es ist so, dass wir nicht hingehen. Ich meine, wir haben keine Zeit.",
        // An apology at the start of a sentence.
        "Ich komme später. Sorry, ich habe den Bus verpasst.",
        "Mir tut es leid, dass ich zu spät bin. Sorry, ich habe den Bus verpasst.",
        // An answer to a question.
        "Kommst du morgen? Nein, ich komme übermorgen.",
        // A negation repeats the point.
        "Non lo so, no, non credo.",
        "I'm not sure, no, I don't think so.",
        // "nein" and "no" as ordinary words.
        "Ich sage nein zu diesem Vorschlag.",
        "There is no way to know, no reason to guess.",
        "Das ist kein Problem, nein, Sie können gerne kommen.",
        "Ich meine das ernst.",
        // No punctuation around the marker.
        "Er sagte nein und ging.",
    ])
    func leavesNonCorrections(input: String) {
        #expect(clean(input) == input)
    }

    @Test("Line breaks are kept")
    func keepsLineBreaks() {
        #expect(clean("Hallo,\näh, wie geht's?") == "Hallo,\nWie geht's?")
    }

    // MARK: - Through the whole pipeline

    @Test("The post-processor removes disfluencies before the dictionary, and can leave them in")
    func pipeline() {
        let dictionary = UserDictionary.parse("neue Zeile -> \\n")
        #expect(TextPostProcessor.process("Ähm, danke. Neue Zeile. Bis bald.", dictionary: dictionary)
                == "Danke.\nBis bald.")
        #expect(TextPostProcessor.process("M.", dictionary: dictionary) == "")
        #expect(TextPostProcessor.process("Ähm, danke.", dictionary: dictionary, removeDisfluencies: false)
                == "Ähm, danke.")
    }

    // MARK: - More fillers and repeated words (#123)

    @Test("English like and you know between commas go; elsewhere and in other languages they stay")
    func likeAndYouKnow() {
        #expect(clean("It was, like, really slow, you know, so I restarted it.") == "It was really slow, so I restarted it.")
        for text in ["I like the new design, and I know you like it too.", "Do you know the way?",
                     "Fruits like apples are healthy.", "Like.", "Das war, like, echt langsam."] {
            #expect(clean(text) == text, "\(text)")
        }
    }

    @Test("A repeated function word is written once; real doubles, numbers, names and repeats across a comma stay")
    func repeatedWords() {
        #expect(clean("We are still waiting on the the new terms page.") == "We are still waiting on the new terms page.")
        #expect(clean("Das ist ist wirklich ein Problem.") == "Das ist wirklich ein Problem.")
        for text in ["Die Leute, die die Rechnung bezahlt haben, bekommen eine Bestätigung.",
                     "Ich weiss, dass das das beste Angebot ist.", "He said that that was the plan, and it had had no effect.",
                     "Nous nous voyons demain.", "Vous vous trompez.", "It was very very good.", "Zimmer 4 4 ist frei.",
                     "Wir fliegen nach Bora Bora.", "Nein, nein, das passt.", "I told you you were right.",
                     "What it was was odd.", "Log in in the app.", "Turn it on on Monday.", "Ich weiss nicht, ob es es schafft.",
                     "Ce qui est est.", "Will will come later.", "No no quiero eso."] {
            #expect(clean(text) == text, "\(text)")
        }
    }

    @Test("A function word said three times is a stutter, even one that is doubled in real sentences; content words, numbers and names stay")
    func tripleRepeats() {
        #expect(clean("Wir müssen mit mit mit dem Kunden reden.") == "Wir müssen mit dem Kunden reden.")
        #expect(clean("I think you you you should call her.") == "I think you should call her.")
        #expect(clean("Das ist ist ist gut.") == "Das ist gut.")
        for text in ["Das war sehr sehr sehr gut.", "Nein nein nein, so nicht.", "Der Code ist 4 4 4 4.",
                     "Wir fahren nach Bora Bora Bora.", "Ich weiss, dass das das beste Angebot ist."] {
            #expect(clean(text) == text, "\(text)")
        }
    }

    @Test("So, and (not in English) Also, at a sentence start go; Also gut and a lone So. stay")
    func sentenceStarters() {
        #expect(clean("Also, ähm, kannst du dem Team sagen, dass sich der Launch verschiebt?")
                == "Kannst du dem Team sagen, dass sich der Launch verschiebt?")
        #expect(clean("Also gut, dann machen wir es so.") == "Also gut, dann machen wir es so.")
        #expect(clean("So, can you send it?") == "Can you send it?")
        #expect(clean("Also, bring the keys tomorrow.") == "Also, bring the keys tomorrow.")
        #expect(clean("So.") == "So.")
    }

    @Test("With the clean-up off, none of the new rules runs")
    func offLeavesAll() {
        let text = "So, it was, like, the the best."
        #expect(TextPostProcessor.process(text, dictionary: .empty, removeDisfluencies: false) == text)
    }
}
