import Testing
@testable import MurmeliKit

@Suite("Dictionary file", .timeLimit(.minutes(1)))
struct UserDictionaryTests {

    @Test("Reads terms and replacements, skips comments and blank lines")
    func parsesEntries() {
        let dictionary = UserDictionary.parse("""
            # comment
            Kubernetes

              Zürichsee
            chat gpt -> ChatGPT
            neue Zeile → \\n
            """)
        #expect(dictionary.terms == ["Kubernetes", "Zürichsee"])
        #expect(dictionary.replacements == [
            DictionaryReplacement(pattern: "chat gpt", replacement: "ChatGPT"),
            DictionaryReplacement(pattern: "neue Zeile", replacement: "\n"),
        ])
    }

    @Test("Keeps the first spelling of a duplicate term")
    func deduplicatesTerms() {
        let dictionary = UserDictionary.parse("Murmeli\nmurmeli\nMURMELI")
        #expect(dictionary.terms == ["Murmeli"])
    }

    @Test("Ignores a replacement without a left side")
    func ignoresEmptyPattern() {
        #expect(UserDictionary.parse("-> nothing").replacements.isEmpty)
    }

    @Test("Unescapes tabs, line breaks and backslashes, keeps unknown escapes")
    func unescapes() {
        #expect(UserDictionary.unescape("a\\nb\\tc\\\\d\\x") == "a\nb\tc\\d\\x")
    }

    @Test("Boost terms include replacement targets but not commands or short words")
    func boostTerms() {
        let dictionary = UserDictionary.parse("""
            Kubernetes
            ok
            chat gpt -> ChatGPT
            new line -> \\n
            kubernetis -> Kubernetes
            """)
        #expect(dictionary.boostTerms == ["Kubernetes", "ChatGPT"])
        #expect(dictionary.aliasesByTerm["Kubernetes"] == ["kubernetis"])
        #expect(dictionary.aliasesByTerm["\n"] == nil)
    }

    @Test("The template parses to an empty dictionary")
    func templateIsEmpty() {
        #expect(UserDictionary.parse(UserDictionary.template).isEmpty)
    }
}
