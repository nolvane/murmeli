import Foundation
import Testing
@testable import MurmeliKit

/// The check of a result in another language (#65's check, reused by the edit model test of #101): conditions,
/// warnings, deadlines and names counted in each side's own language.
struct TranslationCheckTests {

    private func check(_ original: String, _ result: String, from language: String, into target: String)
        -> RewriteCheck.Failure? {
        RewriteCheck.failure(original: original, rewritten: result, language: language, target: target)
    }

    @Test("A good translation passes")
    func goodTranslationPasses() {
        #expect(check("Hallo Lukas, ich komme heute etwas später, weil der Zug in Olten stehen geblieben ist.",
                      "Hi Lukas, I'll be a bit late today because the train got stuck in Olten.", from: "de", into: "en") == nil)
        #expect(check("Peux-tu envoyer les 40 pièces à Madame Favre avant vendredi ?",
                      "Kannst du die 40 Stück vor Freitag an Frau Favre schicken?", from: "fr", into: "de") == nil)
    }

    @Test("A condition may become plain if; a dropped one is sent back")
    func conditions() {
        #expect(check("Wir grillieren nur falls es nicht regnet.", "We'll barbecue only if it doesn't rain.",
                      from: "de", into: "en") == nil)
        #expect(check("Wir grillieren nur falls es nicht regnet.", "We'll barbecue if it doesn't rain.",
                      from: "de", into: "en") == nil)
        #expect(check("Wir grillieren nur falls es nicht regnet.", "We'll have a barbecue tomorrow evening.",
                      from: "de", into: "en") == .conditionLost)
        #expect(check("Viens à condition que tu sois à l'heure.", "Vieni a condizione che tu sia puntuale.",
                      from: "fr", into: "it") == nil)
    }

    @Test("A warning in the target's words passes; a dropped one is sent back")
    func warnings() {
        #expect(check("Achtung, der Boden im Gang ist noch nass.", "Careful, the floor in the hallway is still wet.",
                      from: "de", into: "en") == nil)
        #expect(check("Achtung, der Boden im Gang ist noch nass.", "The floor in the hallway is still wet.",
                      from: "de", into: "en") == .warningLost)
    }

    @Test("A deadline may become by or vor; a dropped one is sent back")
    func deadlines() {
        #expect(check("Schick mir den Bericht bitte bis Freitag.", "Please send me the report by Friday.",
                      from: "de", into: "en") == nil)
        #expect(check("Envoie-moi le rapport avant vendredi.", "Schick mir den Bericht vor Freitag.",
                      from: "fr", into: "de") == nil)
        #expect(check("Schick mir den Bericht bitte bis Freitag.", "Please send me the report on Friday.",
                      from: "de", into: "en") == .deadlineLost)
    }

    @Test("A place name without its accents is the same name; a dropped name is sent back")
    func names() {
        // The spell checker of the dictation's language, which doesn't know the two names.
        let known: (String) -> Bool = { !["Lukas", "Zürich"].contains($0) }
        let original = "Wir treffen morgen Lukas in Zürich am Bahnhof."
        func check(_ result: String, into target: String?) -> RewriteCheck.Failure? {
            RewriteCheck.failure(original: original, rewritten: result, language: "de", target: target,
                                 isKnownWord: known)
        }
        #expect(check("Tomorrow we'll meet Lukas at the station in Zurich.", into: "en") == nil)
        #expect(check("Tomorrow we'll meet at the station in Zurich.", into: "en") == .nameMissing)
        // A rewrite in the same language still needs the accents.
        #expect(check("Wir treffen morgen Lukas in Zurich am Bahnhof.", into: nil) == .nameMissing)
    }

    @Test("A result left in the dictation's language, or in a third one, is sent back")
    func language() {
        #expect(check("Kannst du mir bitte die Unterlagen für das Treffen schicken?",
                      "Könnten Sie mir bitte die Unterlagen für das Treffen schicken?", from: "de", into: "en")
                == .languageChanged)
        #expect(check("Kannst du mir bitte die Unterlagen für das Treffen schicken?",
                      "Pourriez-vous m'envoyer les documents pour la réunion ?", from: "de", into: "en")
                == .languageChanged)
        #expect(check("Kannst du mir bitte die Unterlagen für das Treffen schicken?",
                      "Could you please send me the documents for the meeting?", from: "de", into: "en") == nil)
    }
}
