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
            mac book -> MacBook
            neue Zeile → \\n
            """)
        #expect(dictionary.terms == ["Kubernetes", "Zürichsee"])
        #expect(dictionary.replacements == [
            DictionaryReplacement(pattern: "mac book", replacement: "MacBook"),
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
            mac book -> MacBook
            new line -> \\n
            kubernetis -> Kubernetes
            """)
        #expect(dictionary.boostTerms == ["Kubernetes", "MacBook"])
        #expect(dictionary.aliasesByTerm["Kubernetes"] == ["kubernetis"])
        #expect(dictionary.aliasesByTerm["\n"] == nil)
    }

    @Test("The template parses to an empty dictionary")
    func templateIsEmpty() {
        #expect(UserDictionary.parse(UserDictionary.template).isEmpty)
    }

    /// The example rules in the template, as they parse once someone removes the leading "#".
    /// Only the indented example lines with an arrow count: the prose lines would parse as words
    /// or, like "what the model writes -> what you want", as a rule nobody suggests.
    private static var templateExampleRules: [DictionaryReplacement] {
        UserDictionary.template.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("#   "), line.contains("->") || line.contains("→") else { return nil }
            let uncommented = line.drop { $0 == "#" || $0 == " " }
            guard case .replacement(let rule)? = UserDictionary.entry(fromLine: String(uncommented)) else {
                return nil
            }
            return rule
        }
    }

    private static var builtInBreaks: Set<String> {
        Set((FormattingCommands.lineBreak + FormattingCommands.paragraphBreak + FormattingCommands.signs.map(\.phrase))
            .map { $0.lowercased() })
    }

    @Test("The template suggests no rule for a break or spoken sign Murmeli already knows (#120)")
    func templateHasNoBuiltInBreakRule() {
        let rules = Self.templateExampleRules
        #expect(rules.contains(DictionaryReplacement(pattern: "mac book", replacement: "MacBook")))
        for rule in rules {
            #expect(!Self.builtInBreaks.contains(rule.pattern.lowercased()), "\(rule.pattern)")
        }
    }

    @Test("The template shows a tab rule with a phrase that is not built in")
    func templateHasTabExample() {
        let tabRules = Self.templateExampleRules.filter { $0.replacement == "\t" }
        #expect(tabRules.count == 1)
        #expect(tabRules.allSatisfy { !Self.builtInBreaks.contains($0.pattern.lowercased()) })
    }

    @Test("The template says that line and paragraph breaks work without an entry, in all five languages")
    func templateNamesBuiltInBreaks() {
        let phrases = [
            "new line", "new paragraph", "neue Zeile", "neuer Absatz", "nouvelle ligne",
            "nouveau paragraphe", "nuova riga", "nuovo paragrafo", "nueva línea", "nuevo párrafo",
        ]
        for phrase in phrases {
            #expect(Self.builtInBreaks.contains(phrase.lowercased()), "\(phrase) is not built in")
            #expect(UserDictionary.template.contains("\"\(phrase)\""), "\(phrase)")
        }
        #expect(UserDictionary.template.contains("need no entry"))
    }
}
