import Foundation

/// Whether a dictionary word is also an ordinary one (#290, D-152): "IT" writes every "it" that way, since the dictionary
/// matches whole words whatever their case.
public enum OrdinaryWord {
    /// The word to look up in the spell checker, nil when the entry can't change an ordinary word: several words, no letters,
    /// or all lowercase, which only writes the word as it is.
    public static func lookUp(_ term: String) -> String? {
        let word = term.trimmingCharacters(in: .whitespaces)
        let lower = word.lowercased()
        guard word != lower, word.contains(where: \.isLetter), !word.contains(where: \.isWhitespace) else { return nil }
        return lower
    }
}
