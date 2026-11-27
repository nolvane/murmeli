import Foundation

/// Spoken line and paragraph breaks in the five interface languages ("neuer Absatz", "new line").
///
/// A command counts only when it is said on its own, between pauses: the model then puts punctuation
/// around it ("Danke. Neuer Absatz. Bis morgen."). "Die neue Zeile in der Tabelle" stays as it is.
public enum FormattingCommands {
    static let lineBreak = [
        "neue Zeile", "new line", "next line", "nouvelle ligne", "à la ligne", "nuova riga", "a capo",
        "nueva línea",
    ]
    static let paragraphBreak = [
        "neuer Absatz", "neuen Absatz", "new paragraph", "nouveau paragraphe", "nuovo paragrafo",
        "nuevo párrafo", "punto y aparte",
    ]

    public static func apply(_ text: String) -> String {
        var result = text
        // Paragraphs first, so "neuer Absatz" is never half-matched by something shorter.
        for phrase in paragraphBreak { result = replace(phrase, with: "\n\n", in: result) }
        for phrase in lineBreak { result = replace(phrase, with: "\n", in: result) }
        return result
    }

    private static func replace(_ phrase: String, with breaks: String, in text: String) -> String {
        let words = phrase.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
        // Start of text, after a sentence end (kept), or after a comma, semicolon or colon (dropped);
        // then the phrase and its own punctuation, up to the next word or the end.
        let pattern = "(?:^|(?<=[.!?])|[,;:])[ \\t]*" + words.joined(separator: "\\s+")
            + "(?![\\p{L}\\p{N}])[ \\t]*(?:[.,;:!?]+[ \\t]*|$)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let start = result.distance(from: result.startIndex, to: range.lowerBound)
            result.replaceSubrange(range, with: breaks)
            let after = result.index(result.startIndex, offsetBy: start + breaks.count)
            if after < result.endIndex {
                result.replaceSubrange(after...after, with: String(result[after]).uppercased())
            }
        }
        return result
    }
}
