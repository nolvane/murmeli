import Foundation
import Testing
@testable import MurmeliKit

/// Translating a dictation with the translate shortcut (#65, D-52): which pairs translate, the check
/// across languages, the time limit and the fallback. Apple's Translation framework is passed in.
struct TranslationTests {

    private func check(_ original: String, _ result: String, from language: String, into target: String)
        -> RewriteCheck.Failure? {
        RewriteCheck.failure(original: original, rewritten: result, language: language, target: target)
    }

    private func translate(_ text: String, from language: String? = "de", into target: String? = "en",
                           swiss: Bool = false, limit: Duration = .seconds(3),
                           _ reply: @escaping @Sendable (String) async throws -> String) async -> RewriteFlow.Outcome {
        await TranslateFlow.run(text, language: language, target: target, swissSpelling: swiss, timeLimit: limit,
                                offered: ["en", "de", "fr", "it"], translate: { text, _, _ in try await reply(text) })
    }

    @Test("Only pairs of two different supported languages translate, into an offered target")
    func pairs() {
        #expect(TranslateFlow.translates(from: "de", to: "en"))
        #expect(TranslateFlow.translates(from: "fr", to: "en"))
        #expect(!TranslateFlow.translates(from: "en", to: "en"))
        #expect(!TranslateFlow.translates(from: "es", to: "en"))
        #expect(!TranslateFlow.translates(from: nil, to: "en"))
        #expect(!TranslateFlow.translates(from: "de", to: nil))
        #expect(!TranslateFlow.translates(from: "de", to: "es"))
        #expect(!TranslateFlow.translates(from: "de", to: "tlh"))
        // German, French and Italian are offered too, each from the other supported languages (#201, D-103).
        #expect(TranslateFlow.targets == ["en", "de", "fr", "it"])
        #expect(TranslateFlow.translates(from: "fr", to: "de"))
        #expect(TranslateFlow.translates(from: "en", to: "it"))
        #expect(TranslateFlow.translates(from: "it", to: "fr"))
        #expect(!TranslateFlow.translates(from: "de", to: "de"))
    }

    // MARK: - Flow

    @Test("A good translation is pasted, with Swiss spelling on a German result")
    func flowGood() async {
        #expect(await translate("Bitte schick mir das bis Freitag.") { _ in " Please send it to me by Friday. " }
                == .rewritten("Please send it to me by Friday."))
        #expect(await translate("Can you please send it by Friday?", from: "en", into: "de", swiss: true) { _ in
            "Kannst du es bitte bis Freitag schicken? Grüße"
        } == .rewritten("Kannst du es bitte bis Freitag schicken? Grüsse"))
    }

    @Test("A translation that loses a fact, a warning, a condition or the language is not pasted")
    func flowChecked() async {
        #expect(await translate("Der Zug fährt um 7 Uhr ab.") { _ in "The train leaves at 8." }
                == .original(.check(.numberChanged)))
        #expect(await translate("Achtung, der Boden ist nass.") { _ in "The floor is wet." }
                == .original(.check(.warningLost)))
        #expect(await translate("Wir grillieren nur falls es nicht regnet.") { _ in "We'll barbecue tomorrow." }
                == .original(.check(.conditionLost)))
        #expect(await translate("Kannst du mir die Unterlagen schicken?") { text in text }
                == .original(.check(.languageChanged)))
    }

    @Test("A time of day moved by the translation is not pasted: halb zehn is half past nine")
    func flowTimes() async {
        let text = "Ich komme gegen halb zehn vorbei."
        #expect(await translate(text, into: "fr") { _ in "Je passerai vers dix heures et demie." }
                == .original(.check(.timeChanged)))
        #expect(await translate(text, into: "it") { _ in "Passerò verso le dieci e mezza." }
                == .original(.check(.timeChanged)))
        #expect(await translate(text, into: "fr") { _ in "Je passerai vers neuf heures et demie." }
                == .rewritten("Je passerai vers neuf heures et demie."))
        #expect(await translate(text) { _ in "I'll come by around half past nine." }
                == .rewritten("I'll come by around half past nine."))
        // Digits count as written, as in a rewrite: "15 Uhr" as "3 p.m." is sent back (a false alarm that only costs
        // the translation).
        #expect(await translate("Der Zug fährt um 15 Uhr.") { _ in "The train leaves at 3 p.m." }
                == .original(.check(.numberChanged)))
    }

    @Test("An error, a missing language or the time limit pastes the text as it was")
    func flowFallback() async {
        struct NotInstalled: Error {}
        #expect(await translate("Bitte schick mir das bis Freitag.") { _ in throw NotInstalled() } == .original(.failed))
        #expect(await translate("Bitte schick mir das bis Freitag.", limit: .milliseconds(50)) { _ in
            try await Task.sleep(for: .seconds(2))
            return "Please send it to me by Friday."
        } == .original(.timedOut))
        var called = false
        let outcome = await TranslateFlow.run("Hola", language: "es", target: "en", swissSpelling: false,
                                              translate: { _, _, _ in "Hello" })
        called = outcome != .original(.unsupportedLanguage)
        #expect(!called)
        #expect(await translate("Hello there", from: "en", into: "en") { _ in "x" } == .original(.unsupportedLanguage))
    }

    @Test("The time limit grows with the text and stays bounded")
    func limit() {
        #expect(TranslateFlow.timeLimit(words: 0) == .seconds(3))
        #expect(TranslateFlow.timeLimit(words: 200) > .seconds(3))
        #expect(TranslateFlow.timeLimit(words: 100_000) == .seconds(8))
    }

    // MARK: - The check across languages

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

    @Test("Measured false alarms pass: French s'il for if, the lowercase words of a place name")
    func measuredFalseAlarms() {
        #expect(check("Wir fahren nur falls es am Samstag nicht schneit.",
                      "Nous ne partons que s'il ne neige pas samedi.", from: "de", into: "fr") == nil)
        #expect(check("Ci vediamo davanti alla stazione di Bellinzona.",
                      "See you in front of the Bellinzona station.", from: "it", into: "en") == nil)
        #expect(check("Ci vediamo davanti alla stazione di Bellinzona.",
                      "See you in front of the station.", from: "it", into: "en") == .nameMissing)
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

@Suite("Translate shortcut")
struct TranslateShortcutTests {
    @Test("The suggested translate shortcut is ⌥⇧T and differs from every other suggested shortcut")
    func defaultTranslate() {
        // 17 is the T key on QWERTY and QWERTZ alike (#201, D-103).
        #expect(Shortcut.defaultTranslate == .combo(keyCode: 17, modifiers: [.option, .shift]))
        let others: [Shortcut] = [.defaultPushToTalk, .defaultToggle, .defaultPasteLast, .defaultNote, .defaultReadAloud]
        #expect(!others.contains(.defaultTranslate))
    }

    @Test("English is the first target, so a missing or unknown stored target reads as English")
    func firstTarget() {
        #expect(TranslateFlow.targets.first == "en")
    }

    /// Raw flags with right ⌘ held.
    private var rightCommandDown: UInt { Shortcut.Modifiers.command.rawValue | ModifierKey.rightCommand.deviceMask }

    @Test("A tap of right ⌘ starts and ends a translated dictation")
    func rightCommandTap() {
        let key = ModifierKey.rightCommand, start = Date(timeIntervalSinceReferenceDate: 1_000)
        var tracker = ModifierHoldTracker(role: .toggle)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: rightCommandDown, at: start).isEmpty)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 0.15) == [.toggle])
    }

    @Test("⌘C, ⌘⇧ and a long hold with right ⌘ don't translate")
    func rightCommandShortcutsLeftAlone() {
        let key = ModifierKey.rightCommand, start = Date(timeIntervalSinceReferenceDate: 1_000)
        // ⌘C typed with right ⌘.
        var copy = ModifierHoldTracker(role: .toggle)
        _ = copy.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: rightCommandDown, at: start)
        _ = copy.keyDown(at: start + 0.1)
        #expect(copy.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 0.2).isEmpty)
        // Shift joins in (⌘⇧4 and similar).
        var shift = ModifierHoldTracker(role: .toggle)
        _ = shift.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: rightCommandDown, at: start)
        let withShift = rightCommandDown | Shortcut.Modifiers.shift.rawValue | ModifierKey.leftShift.deviceMask
        _ = shift.flagsChanged(key: key, keyCode: ModifierKey.leftShift.rawValue, rawFlags: withShift, at: start + 0.1)
        #expect(shift.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 0.2).isEmpty)
        // Held, then let go without typing.
        var held = ModifierHoldTracker(role: .toggle)
        _ = held.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: rightCommandDown, at: start)
        #expect(held.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 1).isEmpty)
    }
}
