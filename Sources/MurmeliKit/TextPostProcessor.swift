import Foundation

/// Cleans up a raw transcript: removes fillers and self-corrections, applies the dictionary and
/// tidies whitespace.
public enum TextPostProcessor {

    /// - Parameters:
    ///   - removeDisfluencies: Drop filler sounds and self-corrections (see `Disfluencies`).
    ///   - swissSpelling: Write "ss" for "ß" and 30'000 for 30.000 (see `SwissSpelling`). Runs before the
    ///     dictionary, so your own replacements have the last word.
    public static func process(_ text: String, dictionary: UserDictionary, removeDisfluencies: Bool = true,
                               swissSpelling: Bool = false) -> String {
        processCounting(text, dictionary: dictionary, removeDisfluencies: removeDisfluencies,
                        swissSpelling: swissSpelling).text
    }

    /// `process`, also saying how often each dictionary entry was used (#109): a replacement each time it was
    /// applied, a word each time it is in the result as a whole word.
    public static func processCounting(_ text: String, dictionary: UserDictionary, removeDisfluencies: Bool = true,
                                       swissSpelling: Bool = false) -> (text: String, hits: DictionaryHits) {
        var hits = DictionaryHits()
        var result = collapseSpaces(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if removeDisfluencies { result = Disfluencies.clean(result) }
        guard !result.isEmpty else { return ("", hits) }
        if swissSpelling { result = SwissSpelling.apply(result) }
        result = FormattingCommands.apply(result)

        // Longest patterns first, so "mac book pro" wins over "mac book".
        let rules = dictionary.replacements.sorted { $0.pattern.count > $1.pattern.count }
        for rule in rules {
            let applied: Int
            if rule.isCommand {
                (result, applied) = applyCommand(rule, to: result)
            } else {
                (result, applied) = replaceCountingWholeWords(rule.pattern, with: rule.replacement, in: result)
            }
            if applied > 0 { hits.replacements[DictionaryUsage.replacementKey(rule), default: 0] += applied }
        }

        // Fix the casing of dictionary terms the model already got right apart from case, counting them on the
        // way: later passes only change case, so each count is the one in the result.
        for term in dictionary.terms.sorted(by: { $0.count > $1.count }) {
            let (fixed, found) = replaceCountingWholeWords(term, with: term, in: result)
            result = fixed
            if found > 0 { hits.terms[DictionaryUsage.termKey(term), default: 0] += found }
        }
        // Pack words get their spelling too, but no counts: they are not your own words (D-68). Only words the text
        // holds at all are matched, so a pack costs a substring search per word.
        let lowered = result.lowercased()
        let own = Set((dictionary.terms + dictionary.replacements.filter { !$0.isCommand }.map(\.replacement))
            .map { $0.lowercased() })
        for word in dictionary.packWords.sorted(by: { $0.count > $1.count })
        where !own.contains(word.lowercased()) && lowered.contains(word.lowercased()) {
            result = replaceCountingWholeWords(word, with: word, in: result).text
        }

        return (tidy(result), hits)
    }

    // MARK: - Matching

    /// Regex for `phrase` as whole words, case-insensitive, flexible whitespace between words.
    static func wholeWordPattern(for phrase: String) -> String {
        let words = phrase.split(whereSeparator: \.isWhitespace).map {
            NSRegularExpression.escapedPattern(for: String($0))
        }
        return "(?<![\\p{L}\\p{N}_])" + words.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}_])"
    }

    static func replaceWholeWords(_ phrase: String, with replacement: String, in text: String) -> String {
        replaceCountingWholeWords(phrase, with: replacement, in: text).text
    }

    /// One regex for both: the text with `phrase` replaced, and how many times it was.
    static func replaceCountingWholeWords(_ phrase: String, with replacement: String,
                                          in text: String) -> (text: String, count: Int) {
        guard !phrase.trimmingCharacters(in: .whitespaces).isEmpty,
              let regex = try? NSRegularExpression(
                pattern: wholeWordPattern(for: phrase), options: [.caseInsensitive])
        else { return (text, 0) }
        let range = NSRange(text.startIndex..., in: text)
        let count = regex.numberOfMatches(in: text, range: range)
        guard count > 0 else { return (text, 0) }
        return (regex.stringByReplacingMatches(
            in: text, options: [], range: range,
            withTemplate: NSRegularExpression.escapedTemplate(for: replacement)), count)
    }

    /// Voice commands such as "new line": drop the commas and spaces the model put
    /// around the spoken words, keep a sentence-ending period before them,
    /// and capitalise the next word. Also says how many times it was applied (#109).
    static func applyCommand(_ rule: DictionaryReplacement, to text: String) -> (text: String, count: Int) {
        let pattern = "[\\s,;:]*" + wholeWordPattern(for: rule.pattern) + "[\\s,.;:!?]*"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return (text, 0)
        }
        var result = text
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let offset = result.distance(from: result.startIndex, to: range.lowerBound)
            result.replaceSubrange(range, with: rule.replacement)
            let afterIndex = result.index(result.startIndex, offsetBy: offset + rule.replacement.count)
            if afterIndex < result.endIndex, rule.replacement.contains("\n") || offset == 0 {
                let next = result[afterIndex]
                result.replaceSubrange(afterIndex...afterIndex, with: String(next).uppercased())
            }
        }
        return (result, matches.count)
    }

    // MARK: - Whitespace

    static func collapseSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
    }

    /// Removes spaces around line breaks and at the ends.
    static func tidy(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "[ ]*\n[ ]*", with: "\n", options: .regularExpression)
        result = result.replacingOccurrences(of: "[ ]{2,}", with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespaces)
    }
}

/// Decides whether a space has to go in front of the dictated text.
public enum SmartSpacing {
    private static let openers: Set<Character> = ["(", "[", "{", "\"", "'", "«", "„", "“", "‘", "/", "-", "@", "#"]
    private static let closersAndPunctuation: Set<Character> = [",", ".", ";", ":", "!", "?", ")", "]", "}", "»", "”", "’"]

    /// - Parameter previousCharacter: The character right before the insertion point, `nil` when unknown
    ///   or at the start of the field.
    public static func needsLeadingSpace(previousCharacter: Character?, text: String) -> Bool {
        guard let previous = previousCharacter, let first = text.first else { return false }
        if previous.isWhitespace || previous.isNewline || openers.contains(previous) { return false }
        if first.isWhitespace || first.isNewline || closersAndPunctuation.contains(first) { return false }
        return true
    }
}
