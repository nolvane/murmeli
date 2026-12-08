import Testing
@testable import MurmeliKit

@Suite("Checks of an edit by voice (#78)")
struct EditChecksTests {

    @Test("Times of day in digits and words are the same time")
    func times() {
        #expect(EditChecks.times(in: "Ich bin gegen halb zehn da.", language: "de") == [570: 1])
        #expect(EditChecks.times(in: "Ich bin gegen 9:30 da.", language: "de") == [570: 1])
        #expect(EditChecks.times(in: "I'll be there at half past nine.", language: "en") == [570: 1])
        #expect(EditChecks.times(in: "Wir treffen uns um acht Uhr.", language: "de") == [480: 1])
        #expect(EditChecks.times(in: "Viertel vor zehn", language: "de") == [585: 1])
        #expect(EditChecks.times(in: "entre huit heures et midi", language: "fr") == [480: 1, 0: 1])
        #expect(EditChecks.times(in: "de 8h à 12h", language: "fr") == [480: 1, 0: 1])
        #expect(EditChecks.times(in: "à huit heures et demie", language: "fr") == [510: 1])
        #expect(EditChecks.times(in: "alle otto e mezza", language: "it") == [510: 1])
        #expect(EditChecks.times(in: "delle sette", language: "it") == [420: 1])
        #expect(EditChecks.times(in: "a quarter to ten", language: "en") == [585: 1])
    }

    @Test("Numbers that are no time are not taken for one")
    func noTimes() {
        #expect(EditChecks.times(in: "Wir bestellen 40 Stück für 12'800 Franken.", language: "de").isEmpty)
        #expect(EditChecks.times(in: "Das Budget steigt um zwei Prozent.", language: "de").isEmpty)
        #expect(EditChecks.times(in: "On se voit cet après-midi.", language: "fr").isEmpty)
        #expect(EditChecks.times(in: "le tre cose da fare", language: "it").isEmpty)
    }

    @Test("An edit that changes a time of day is sent back; the same time in other words passes")
    func timeChanged() {
        let text = "Fangt ruhig schon ohne mich an, ich bin gegen halb zehn da."
        for wrong in ["Fangen Sie ruhig ohne mich an, ich bin gegen zehn Uhr da.",
                      "Fangen Sie ruhig ohne mich an, ich bin gegen zehn da."] {
            #expect(RewriteCheck.failure(original: text, rewritten: wrong, language: "de", instruction: "mach es formeller")
                    == .timeChanged)
        }
        #expect(RewriteCheck.failure(original: text, rewritten: "Start without me, I'll be there around half past ten.",
                                     language: "de", target: "en", instruction: "translate it into English") == .timeChanged)
        #expect(RewriteCheck.failure(original: text, rewritten: "Start without me, I'll be there around half past nine.",
                                     language: "de", target: "en", instruction: "translate it into English") == nil)
        #expect(RewriteCheck.failure(original: text, rewritten: "Fangt ohne mich an, ich bin um 9:30 da.",
                                     language: "de", instruction: "mach es kürzer") == nil)
    }

    @Test("A time in digits is the time as written: other digits on the same clock are another time")
    func digitTimes() {
        let check = { (text: String, result: String) in
            RewriteCheck.failure(original: text, rewritten: result, language: "de", instruction: "mach es kürzer")
        }
        #expect(check("Wir treffen uns morgen um 15 Uhr im Büro.", "Treffen morgen um 3 Uhr im Büro.") == .timeChanged)
        #expect(check("Wir treffen uns morgen um 9:30 im Büro.", "Treffen morgen um 21:30 im Büro.") == .timeChanged)
        // A number before the German "am" is read as a time and so stays exactly.
        #expect(check("Wir liefern 20 am Montag und 5 am Dienstag.", "Wir liefern 8 am Montag und 5 am Dienstag.") == .timeChanged)
        #expect(check("Wir treffen uns morgen um 15 Uhr im Büro.", "Treffen morgen um 15:00 im Büro.") == nil)
        #expect(EditChecks.parsedTimes(in: "at 2 pm", language: "en").digits == [840: 1])
        #expect(RewriteCheck.failure(original: "We meet at 2 pm.", rewritten: "We meet at 14:00.", language: "en",
                                     instruction: "make it shorter") == nil)
        #expect(RewriteCheck.failure(original: "La livraison est prévue entre 8 heures et midi.",
                                     rewritten: "Livraison 8h-12h.", language: "fr", instruction: "raccourcis ce texte") == nil)
    }

    @Test("A time the instruction names may replace the text's")
    func namedTime() {
        #expect(RewriteCheck.failure(original: "Wir treffen uns um acht Uhr.", rewritten: "Wir treffen uns um neun Uhr.",
                                     language: "de", instruction: "ändere die Zeit auf neun Uhr") == nil)
        // Another time of the text still may not go.
        #expect(RewriteCheck.failure(original: "Treffen um 9 Uhr, Mittagessen um 12 Uhr.", rewritten: "Treffen um 10 Uhr.",
                                     language: "de", instruction: "ändere 9 Uhr auf 10 Uhr") == .timeChanged)
        #expect(RewriteCheck.failure(original: "Treffen um 9 Uhr, Mittagessen um 12 Uhr.",
                                     rewritten: "Treffen um 10 Uhr, Mittagessen um 12 Uhr.",
                                     language: "de", instruction: "ändere 9 Uhr auf 10 Uhr") == nil)
    }

    @Test("A translated place name is still the name")
    func placeNames() {
        #expect(EditChecks.hasPlace("Zürichsee", in: "a walk along Lake Zurich"))
        #expect(EditChecks.hasPlace("Winterthur", in: "le train pour Winterthour"))
        #expect(!EditChecks.hasPlace("Zürichsee", in: "a walk along the lake"))
        #expect(RewriteCheck.missesName(of: "Wir gehen am Zürichsee spazieren.", in: "We walk along Lake Zurich.",
                                        isKnownWord: nil, translating: true) == false)
    }

    @Test("A condition worded otherwise in an edit is kept; dropped, it is still caught")
    func looseConditions() {
        let text = "Tu peux venir, à condition que tu apportes le dessert."
        #expect(RewriteCheck.failure(original: text, rewritten: "Vous pouvez venir si vous apportez le dessert.",
                                     language: "fr", instruction: "rends-le plus formel") == nil)
        #expect(RewriteCheck.failure(original: text, rewritten: "Vous pouvez venir et apporter le dessert.",
                                     language: "fr", instruction: "rends-le plus formel") == .conditionLost)
        // Without an instruction the rewrite's rule is as before.
        #expect(RewriteCheck.failure(original: text, rewritten: "Vous pouvez venir si vous apportez le dessert.",
                                     language: "fr") == .conditionLost)
    }

    @Test("\"More formal\" that stays familiar is sent back, in German, French and Italian")
    func formalAddress() {
        #expect(RewriteCheck.failure(original: "Weisst du, ob das Kino offen hat?", rewritten: "Weisst du, ob das Kino geöffnet hat?",
                                     language: "de", instruction: "mach es formeller") == .informalAddress)
        #expect(RewriteCheck.failure(original: "Weisst du, ob das Kino offen hat?", rewritten: "Wissen Sie, ob das Kino geöffnet hat?",
                                     language: "de", instruction: "mach es formeller") == nil)
        #expect(RewriteCheck.failure(original: "Ciao Marco, ci vediamo alle otto?", rewritten: "Ciao Marco, ci vediamo alle otto?",
                                     language: "it", instruction: "rendilo più formale") == .informalAddress)
        #expect(RewriteCheck.failure(original: "Tu viens demain ?", rewritten: "Tu viendras demain ?",
                                     language: "fr", instruction: "make it more formal") == .informalAddress)
        // Shorter may keep the familiar address.
        #expect(RewriteCheck.failure(original: "Weisst du, ob das Kino am Sonntag offen hat?", rewritten: "Weisst du, ob das Kino offen hat?",
                                     language: "de", instruction: "mach es kürzer") == nil)
    }
}
