import Testing
@testable import MurmeliKit

@Suite("Replying to selected text, model test (#119)", .timeLimit(.minutes(1)))
struct ReplyTests {

    @Test("The message and the instruction go in their tags, after the worked examples; Spanish and developer get none")
    func prompt() throws {
        let chat = try #require(ReplyPrompt.chatML(for: "sag ihr, dass ich komme", message: "Kommst du am Samstag?",
                                                   language: "de", style: .informal))
        #expect(chat.contains("<message>Kommst du am Samstag?</message>\n<instruction>sag ihr, dass ich komme</instruction>"))
        #expect(chat.contains(RewritePrompt.styleText(.informal)))
        for language in ["de", "fr", "it", "en"] {
            #expect(ReplyPrompt.chatML(for: "x", message: "y", language: language, style: .formal) != nil)
        }
        #expect(ReplyPrompt.chatML(for: "x", message: "y", language: "es", style: .formal) == nil)
        #expect(ReplyPrompt.chatML(for: "x", message: "y", language: "de", style: .developer) == nil)
    }

    private func check(_ instruction: String, _ reply: String, _ message: String, style: RewriteStyle = .formal)
        -> RewriteCheck.Failure? {
        RewriteCheck.failure(original: instruction, rewritten: reply, language: "de", style: style, context: message)
    }

    @Test("A number from the message is allowed, an invented one is not, and the instruction's numbers stay")
    func numbers() {
        let message = "Können wir den Termin am 14. März um 10 Uhr machen?"
        #expect(check("sag ja, das passt mir", "Ja, der 14. März um 10 Uhr passt mir.", message) == nil)
        #expect(check("sag ja, das passt mir", "Ja, der 15. März um 10 Uhr passt mir.", message) == .numberChanged)
        #expect(check("sag, dass ich erst um 11 kann", "Ich kann leider erst um 10 Uhr.", message) == .numberChanged)
    }

    @Test("A reply may be much longer than a short instruction, but not without end; a question is no added question")
    func lengthAndQuestions() {
        let message = "Hast du am Wochenende Zeit?"
        #expect(check("sag ja", "Hallo, ja, am Wochenende habe ich Zeit. Was schlägst du vor?", message,
                      style: .informal) == nil)
        #expect(check("sag ja", String(repeating: "Ja, ich habe Zeit. ", count: 40), message) == .tooLong)
    }

    @Test("The flow pastes the dictation when the check fails, and the reply when it passes")
    func flow() async {
        let message = "Können wir den Termin am 14. März um 10 Uhr machen?"
        let failed = await RewriteFlow.reply("sag ja, das passt mir", message: message, language: "de", style: .formal,
                                             swissSpelling: true) { _ in "Ja, der 15. März passt." }
        #expect(failed == .original(.check(.numberChanged)))
        let passed = await RewriteFlow.reply("sag ja, das passt mir", message: message, language: "de", style: .formal,
                                             swissSpelling: true) { _ in "Ja, der 14. März um 10 Uhr passt mir gut." }
        #expect(passed == .rewritten("Ja, der 14. März um 10 Uhr passt mir gut."))
    }

    @Test("A reply that makes the message's offer speaks as its sender and is sent back (D-89)")
    func senderRole() {
        let message = "Guten Tag, wir können Ihnen für die Reparatur den 18. oder den 21. Juni anbieten, jeweils ab 8 Uhr."
        #expect(check("nimm den 21., aber nur wenn der Techniker vor 10 Uhr kommt",
                      "Guten Tag, wir können Ihnen den 21. Juni ab 8 Uhr anbieten, aber nur wenn der Techniker vor 10 Uhr kommt.",
                      message) == .senderRole)
        #expect(check("nimm den 21., aber nur wenn der Techniker vor 10 Uhr kommt",
                      "Guten Tag, gerne nehme ich den 21. Juni, aber nur wenn der Techniker vor 10 Uhr kommt.",
                      message) == nil)
        // The instruction itself makes the offer: then the reply may too.
        #expect(check("sag, wir können ihnen den 18. anbieten", "Wir können Ihnen den 18. Juni anbieten.", message) == nil)
        let english = "Dear Mr Brown, we propose to move the review to Monday 14 July at 3 pm."
        #expect(RewriteCheck.failure(original: "say Monday works", rewritten: "We propose to move the review to Monday 14 July.",
                                     language: "en", style: .formal, context: english) == .senderRole)
        #expect(RewriteCheck.failure(original: "say Monday works", rewritten: "Monday 14 July at 3 pm works for me.",
                                     language: "en", style: .formal, context: english) == nil)
    }

    @Test("A reply in the message's language instead of the instruction's is sent back, sentence by sentence (D-89)")
    func messageLanguage() {
        let french = "Bonjour, pourriez-vous me confirmer votre présence à la séance du 12 mars ?"
        #expect(RewriteCheck.failure(original: "dì che vengo, ma dopo pranzo",
                                     rewritten: "Bonjour, je confirme ma présence, mais après le déjeuner.",
                                     language: "it", style: .formal, context: french) == .languageChanged)
        #expect(RewriteCheck.failure(original: "dì che vengo, ma dopo pranzo",
                                     rewritten: "Buongiorno, confermo la mia presenza alla seduta del 12 marzo. Je viens après le déjeuner.",
                                     language: "it", style: .formal, context: french) == .languageChanged)
        #expect(RewriteCheck.failure(original: "dì che vengo, ma dopo pranzo",
                                     rewritten: "Buongiorno, confermo la mia presenza alla seduta del 12 marzo, ma solo dopo pranzo.",
                                     language: "it", style: .formal, context: french) == nil)
        // A message in the same language changes nothing.
        #expect(ReplyChecks.followsMessageLanguage(reply: "Ja, gerne.", message: "Kommst du auch?", language: "de") == false)
    }
}
