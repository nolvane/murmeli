import Foundation
import Testing
@testable import MurmeliKit

@Suite("How often each dictionary entry was used (#109)", .timeLimit(.minutes(1)))
struct DictionaryUsageTests {

    static let dictionary = UserDictionary.parse("""
        GitHub
        Zürichsee
        mac book -> MacBook
        new line please -> \\n
        """)

    static func hits(_ text: String, dictionary: UserDictionary = dictionary) -> DictionaryHits {
        TextPostProcessor.processCounting(text, dictionary: dictionary, removeDisfluencies: false).hits
    }

    @Test("A word counts each time it comes out as a whole word; a replacement each time it is applied")
    func counts() {
        let hits = Self.hits("I pushed it to github and asked mac book about the Zürichsee.")
        #expect(hits.terms == ["github": 1, "zürichsee": 1])
        let rule = DictionaryUsage.replacementKey(DictionaryReplacement(pattern: "mac book", replacement: "MacBook"))
        #expect(hits.replacements == [rule: 1])
    }

    @Test("Twice in one dictation counts twice; a word inside another word does not count")
    func twiceAndWholeWords() {
        let hits = Self.hits("GitHub, GitHub and GitHubber")
        #expect(hits.terms == ["github": 2])
    }

    @Test("A word a replacement writes counts in both lists")
    func replacementOutputCountsAsWord() {
        let dictionary = UserDictionary.parse("MacBook\nmac book -> MacBook")
        let hits = Self.hits("ask mac book", dictionary: dictionary)
        #expect(hits.terms == ["macbook": 1])
        #expect(hits.replacements.values.reduce(0, +) == 1)
    }

    @Test("Voice commands count as applied replacements")
    func commands() {
        let rule = DictionaryReplacement(pattern: "new line please", replacement: "\n")
        #expect(Self.hits("first new line please second").replacements == [DictionaryUsage.replacementKey(rule): 1])
        // With the commas and the period the model put around it, and twice.
        #expect(Self.hits("First, new line please. Second, new line please, third").replacements
                == [DictionaryUsage.replacementKey(rule): 2])
    }

    @Test("Nothing used gives no hits, and counting never changes the text")
    func sameText() {
        #expect(Self.hits("nothing from the dictionary here").isEmpty)
        for text in ["I pushed it to github", "ask mac book new line please now", "", "  zürichsee  "] {
            #expect(TextPostProcessor.processCounting(text, dictionary: Self.dictionary).text
                    == TextPostProcessor.process(text, dictionary: Self.dictionary))
        }
    }

    @Test("Recording adds counts and keeps the latest date")
    func record() {
        var usage = DictionaryUsage()
        let first = Date(timeIntervalSince1970: 1_000)
        let second = Date(timeIntervalSince1970: 2_000)
        usage.record(Self.hits("github github"), at: first)
        usage.record(Self.hits("GitHub"), at: second)
        #expect(usage.entry(forTerm: "GitHub") == DictionaryUsage.Entry(count: 3, lastUsed: second))
        #expect(usage.entry(forTerm: "Zürichsee") == nil)
        usage.record(DictionaryHits(), at: Date(timeIntervalSince1970: 3_000))
        #expect(usage.entry(forTerm: "GitHub")?.lastUsed == second)
    }

    @Test("A removed entry loses its counter, and added again it starts at 0")
    func prune() {
        var usage = DictionaryUsage()
        usage.record(Self.hits("github and mac book"), at: Date(timeIntervalSince1970: 1_000))
        usage.prune(keeping: UserDictionary.parse("Zürichsee"))
        #expect(usage.isEmpty)
        usage.prune(keeping: Self.dictionary)
        #expect(usage.entry(forTerm: "GitHub") == nil)
    }

    @Test("Undo after a removal gives an entry its count and date back")
    func restore() {
        var usage = DictionaryUsage()
        usage.record(Self.hits("github and mac book"), at: Date(timeIntervalSince1970: 1_000))
        let before = usage
        let removed: [DictionaryEntry] = [.term("github"), .replacement(DictionaryReplacement(pattern: "Mac Book", replacement: "MacBook")),
                                          .term("never used")]
        let kept = usage.counters(of: removed)
        usage.prune(keeping: UserDictionary.parse("Zürichsee"))
        #expect(usage.isEmpty)
        usage.restore(kept)
        #expect(usage == before)
        // Twice changes nothing, and what counted since stays.
        usage.record(Self.hits("github"), at: Date(timeIntervalSince1970: 2_000))
        usage.restore(kept)
        #expect(usage.entry(forTerm: "GitHub")?.count == 2)
    }

    @Test("Pruning keeps the entries still in the dictionary, whatever their case")
    func pruneKeeps() {
        var usage = DictionaryUsage()
        usage.record(Self.hits("github and mac book"), at: Date(timeIntervalSince1970: 1_000))
        usage.prune(keeping: UserDictionary.parse("GITHUB\nMac Book -> MacBook"))
        #expect(usage.entry(forTerm: "github")?.count == 1)
        #expect(usage.entry(for: DictionaryReplacement(pattern: "mac book", replacement: "MacBook"))?.count == 1)
    }

    @Test("A replacement whose written side changed is a new entry that starts at 0")
    func changedReplacement() {
        var usage = DictionaryUsage()
        usage.record(Self.hits("mac book"), at: Date(timeIntervalSince1970: 1_000))
        #expect(usage.entry(for: DictionaryReplacement(pattern: "mac book", replacement: "MacBook"))?.count == 1)
        #expect(usage.entry(for: DictionaryReplacement(pattern: "mac book", replacement: "Mac Book")) == nil)
    }

    @Test("Survives being stored")
    func codable() throws {
        var usage = DictionaryUsage()
        usage.record(Self.hits("github and mac book"), at: Date(timeIntervalSince1970: 1_000))
        let data = try JSONEncoder().encode(usage)
        #expect(try JSONDecoder().decode(DictionaryUsage.self, from: data) == usage)
    }

    @Test("Counting with 1,000 words costs about as much as the casing pass, well under a main-thread step")
    func fastWithThousandWords() {
        let words = (0..<1_000).map { "Wort\($0)x" }
        let dictionary = UserDictionary.parse(words.joined(separator: "\n"))
        let text = String(repeating: "Ein Satz mit Wort12x und Wort999x darin. ", count: 20)
        _ = TextPostProcessor.processCounting(text, dictionary: dictionary)
        let start = Date()
        let hits = TextPostProcessor.processCounting(text, dictionary: dictionary).hits
        let plainStart = Date()
        _ = TextPostProcessor.process(text, dictionary: dictionary)
        let counting = plainStart.timeIntervalSince(start)
        let plain = Date().timeIntervalSince(plainStart)
        #expect(hits.terms["wort12x"] == 20)
        #expect(counting < max(plain * 3, 0.05))
    }
}
