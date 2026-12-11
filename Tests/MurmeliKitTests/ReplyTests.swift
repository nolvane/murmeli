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
}
