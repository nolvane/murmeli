import Foundation
import Testing
@testable import MurmeliKit

/// Rewriting into another language (#65, D-37): the prompt, its examples and the check across languages.
struct TranslationTests {

    private func check(_ original: String, _ result: String, from language: String, into target: String)
        -> RewriteCheck.Failure? {
        RewriteCheck.failure(original: original, rewritten: result, language: language, target: target)
    }

    @Test("Without a target, or with the dictation's own language, the prompt is the rewrite it always was")
    func sameLanguageUnchanged() {
        for style in RewriteStyle.allCases {
            let plain = RewritePrompt.chatML(for: "Hallo Lukas", language: "de", style: style)
            #expect(plain != nil)
            #expect(RewritePrompt.chatML(for: "Hallo Lukas", language: "de", style: style, target: "de") == plain)
            #expect(RewritePrompt.fixedPart(language: "de", style: style, target: "de")
                    == RewritePrompt.fixedPart(language: "de", style: style))
        }
    }

    @Test("A translation names both languages and shows the target's examples, dictated in the source language")
    func translationPrompt() throws {
        let chat = try #require(RewritePrompt.messages(for: "Ciao", language: "it", style: .formal, target: "en"))
        #expect(chat[0].content.contains("written in Italian and translate it into English"))
        #expect(chat[0].content.contains("Write the result in English only"))
        #expect(!chat[0].content.contains("never translate"))
        let english = try #require(RewritePrompt.examples["en"])
        let dictated = try #require(RewritePrompt.translatedExamples["en"]?["it"])
        for (index, example) in english.enumerated() {
            #expect(chat[1 + 2 * index].content == "<dictation>\(dictated[index])</dictation>")
            #expect(chat[2 + 2 * index].content == example.formal)
        }
        #expect(chat.last?.content == "<dictation>Ciao</dictation>")
        #expect(RewritePrompt.chatML(for: "Hola", language: "it", style: .short, target: "es") == nil)
        #expect(RewritePrompt.chatML(for: "Hola", language: "es", style: .short, target: "en") == nil)
    }

    @Test("Every target has examples dictated in every other language, as in the model test's file")
    func examplesComplete() throws {
        for target in RewritePrompt.languageNames.keys {
            for source in RewritePrompt.languageNames.keys where source != target {
                let texts = try #require(RewritePrompt.translatedExamples[target]?[source], "\(source) to \(target)")
                #expect(texts.count == RewritePrompt.examples[target]?.count)
                #expect(texts.allSatisfy { !$0.contains("ß") })
            }
        }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/model-test/examples.json")
        struct File: Decodable { let translations: [String: [String: [String]]] }
        #expect(try JSONDecoder().decode(File.self, from: Data(contentsOf: file)).translations
                == RewritePrompt.translatedExamples)
    }

    @Test("The model test's translation rules are the app's")
    func promptMatchesModelTest() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/model-test/run.py")
        let source = try String(contentsOf: file, encoding: .utf8)
        let start = try #require(source.range(of: "SYSTEM_TRANSLATING = ("))
        let stop = try #require(source.range(of: "\n)\n", range: start.upperBound..<source.endIndex))
        let block = String(source[start.upperBound..<stop.lowerBound])
        let regex = try NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
        let joined = regex.matches(in: block, range: NSRange(block.startIndex..., in: block)).map {
            String(block[Range($0.range(at: 1), in: block)!])
        }.joined()
        #expect(joined == RewritePrompt.systemTranslating)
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

    @Test("Swiss spelling runs on a German result, whatever the dictation's language")
    func swissSpellingOnResult() async {
        let outcome = await RewriteFlow.run("Can you please send it by Friday?", language: "en", style: .formal,
                                            target: "de", swissSpelling: true) { _ in
            "Könnten Sie es bitte bis Freitag schicken? Grüße"
        }
        #expect(outcome == .rewritten("Könnten Sie es bitte bis Freitag schicken? Grüsse"))
    }

    @Test("A translation that fails the check pastes the dictation as it was")
    func failedTranslationPastesOriginal() async {
        let outcome = await RewriteFlow.run("Bitte bis Freitag schicken, Achtung zerbrechlich.", language: "de",
                                            style: .short, target: "en", swissSpelling: false) { _ in
            "Please send it by Friday."
        }
        #expect(outcome == .original(.check(.warningLost)))
    }
}
