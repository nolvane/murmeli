import Testing
@testable import MurmeliKit

@Suite("Transcript clean-up", .timeLimit(.minutes(1)))
struct TextPostProcessorTests {

    private func process(_ text: String, _ dictionary: String) -> String {
        TextPostProcessor.process(text, dictionary: UserDictionary.parse(dictionary))
    }

    @Test("Trims and collapses whitespace without a dictionary")
    func tidiesWhitespace() {
        #expect(process("  Hello   world.  ", "") == "Hello world.")
        #expect(process("   ", "") == "")
    }

    @Test("Replaces whole words only, ignoring case")
    func replacesWholeWords() {
        let dictionary = "gpt -> GPT"
        #expect(process("I asked Gpt today.", dictionary) == "I asked GPT today.")
        #expect(process("The gpts and chatgpt stay.", dictionary) == "The gpts and chatgpt stay.")
    }

    @Test("Multi-word patterns match across any whitespace, longest rule first")
    func multiWord() {
        let dictionary = """
            chat gpt -> ChatGPT
            chat gpt plus -> ChatGPT Plus
            """
        #expect(process("I pay for chat  gpt plus.", dictionary) == "I pay for ChatGPT Plus.")
        #expect(process("Ask chat gpt.", dictionary) == "Ask ChatGPT.")
    }

    @Test("Fixes the casing of dictionary terms")
    func fixesTermCasing() {
        #expect(process("deploy it on kubernetes.", "Kubernetes") == "deploy it on Kubernetes.")
        #expect(process("Wir segeln auf dem zürichsee.", "Zürichsee") == "Wir segeln auf dem Zürichsee.")
    }

    @Test("Replacement text with dollar signs and backslashes is inserted literally")
    func literalReplacement() {
        #expect(process("price tag", "price tag -> $5 \\\\ each") == "$5 \\ each")
    }

    @Test("Line-break commands drop surrounding commas and capitalise the next word")
    func lineBreakCommand() {
        let dictionary = "neue Zeile -> \\n"
        #expect(process("Hallo zusammen, neue Zeile, wie geht es?", dictionary) == "Hallo zusammen\nWie geht es?")
        #expect(process("Hallo. Neue Zeile. Wie geht es?", dictionary) == "Hallo.\nWie geht es?")
    }

    @Test("A command at the end keeps its line break, so the next dictation starts on a new line")
    func commandAtEnd() {
        #expect(process("Danke. Neue Zeile.", "neue Zeile -> \\n") == "Danke.\n")
    }

    @Test("A command at the start keeps its line break and capitalises what follows")
    func commandAtStart() {
        #expect(process("New line, thanks.", "new line -> \\n") == "\nThanks.")
    }
}

@Suite("Smart spacing", .timeLimit(.minutes(1)))
struct SmartSpacingTests {

    @Test("Adds a space after a word or sentence end")
    func addsSpace() {
        #expect(SmartSpacing.needsLeadingSpace(previousCharacter: "d", text: "Hello"))
        #expect(SmartSpacing.needsLeadingSpace(previousCharacter: ".", text: "Next"))
    }

    @Test("No space at the start, after whitespace or openers, or before punctuation")
    func noSpace() {
        #expect(!SmartSpacing.needsLeadingSpace(previousCharacter: nil, text: "Hello"))
        #expect(!SmartSpacing.needsLeadingSpace(previousCharacter: " ", text: "Hello"))
        #expect(!SmartSpacing.needsLeadingSpace(previousCharacter: "\n", text: "Hello"))
        #expect(!SmartSpacing.needsLeadingSpace(previousCharacter: "(", text: "Hello"))
        #expect(!SmartSpacing.needsLeadingSpace(previousCharacter: "d", text: ", and"))
        #expect(!SmartSpacing.needsLeadingSpace(previousCharacter: "d", text: ""))
    }
}
