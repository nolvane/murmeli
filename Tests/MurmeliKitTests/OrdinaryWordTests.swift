import Testing
@testable import MurmeliKit

/// #290 (D-152)
struct OrdinaryWordTests {
    @Test("Only a single word written otherwise than in lowercase can change an ordinary word", arguments: [
        ("IT", "it"), ("Will", "will"), (" US ", "us"), ("it", nil), ("New York", nil), ("42", nil), ("", nil), ("iPhone", "iphone"),
    ] as [(String, String?)])
    func lookUp(term: String, word: String?) {
        #expect(OrdinaryWord.lookUp(term) == word)
    }
}
