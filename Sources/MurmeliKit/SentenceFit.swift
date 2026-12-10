import Foundation

/// What comes right after the cursor (or after the selection) in the text field the dictation goes to (D-38).
public enum TextAfterCursor: Equatable, Sendable {
    /// The app said: the next few characters, empty at the end of the field.
    case known(String)
    /// The app doesn't say (many Electron apps, no Accessibility access, Murmeli's own last paste).
    case unknown
}

/// Fits a dictation into the sentence around the cursor (#75, D-38): its final punctuation and a space
/// after it, from the text after the cursor. Conservative: when in doubt, the dictation stays as it is,
/// and a capital is never lowered.
public enum SentenceFit {
    private static let punctuation: Set<Character> = [".", ",", ";", ":", "!", "?"]
    /// What the dictation's own end gives way to when punctuation follows.
    private static let droppable: Set<Character> = [".", ",", ";", ":"]
    private static let openers: Set<Character> = ["(", "[", "{", "\"", "'", "«", "»", "„", "“", "‘"]
    /// Short words written with a period that is not a sentence end.
    private static let abbreviations: Set<String> = [
        "etc", "usw", "bzw", "ca", "vgl", "evtl", "inkl", "exkl", "ggf", "usf", "zb", "resp", "allg", "bspw",
        "vs", "approx", "cf", "mr", "mrs", "ms", "dr", "prof", "st", "nr", "tel",
    ]

    /// The dictation fitted to both sides: its end to the text after the cursor, then a space in front
    /// and behind where a word continues. Unknown sides change nothing.
    public static func fit(_ text: String, before: TextBeforeCursor, after: TextAfterCursor) -> String {
        var output = fittingEnd(text, after: after)
        if SmartSpacing.needsLeadingSpace(after: before, text: output) { output = " " + output }
        if SmartSpacing.needsTrailingSpace(text: output, after: after) { output += " " }
        return output
    }

    /// A snippet (#108, D-56): exactly as written, only with the space in front that the text before the cursor needs.
    public static func verbatim(_ text: String, before: TextBeforeCursor) -> String {
        SmartSpacing.needsLeadingSpace(after: before, text: text) ? " " + text : text
    }

    /// The dictation without the final punctuation the text after the cursor makes wrong: a "." before
    /// lowercase text, a ". , ; :" before punctuation. "?", "!", "…" and the period of an abbreviation
    /// or a number stay.
    public static func fittingEnd(_ text: String, after: TextAfterCursor) -> String {
        guard case .known(let following) = after,
              let next = following.first(where: { $0 != " " && $0 != "\t" && $0 != "\u{00A0}" }),
              !next.isNewline, let last = text.last
        else { return text }
        if next.isLetter, next.isLowercase {
            return last == "." && !periodBelongsToWord(text) ? String(text.dropLast()) : text
        }
        if punctuation.contains(next), droppable.contains(last) {
            return last == "." && periodBelongsToWord(text) ? text : String(text.dropLast())
        }
        return text
    }

    /// Whether the final period is part of the last word: "z.B.", "e.g.", "3.", "Dr.", "etc.", "...", "J.".
    static func periodBelongsToWord(_ text: String) -> Bool {
        let withoutPeriod = text.dropLast()
        if withoutPeriod.last == "." { return true }
        let token = withoutPeriod.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).last ?? ""
        var word = Substring(token)
        while let first = word.first, openers.contains(first) { word = word.dropFirst() }
        guard !word.isEmpty else { return true }
        if word.contains(".") || word.contains(where: \.isNumber) { return true }
        guard word.allSatisfy(\.isLetter) else { return true }
        // A single letter is an initial ("J. Muster"); titles are in the list. Short nouns ("Tag") are not.
        if word.count == 1 { return true }
        return abbreviations.contains(word.lowercased())
    }
}

extension SmartSpacing {
    private static let trailingOpeners: Set<Character> = ["(", "[", "{", "\"", "'", "«", "„", "“", "‘", "/", "-", "@", "#"]
    private static let followingClosers: Set<Character> = [",", ".", ";", ":", "!", "?", ")", "]", "}", "»", "”", "’", "…"]

    /// Whether a space has to go after the dictated text, given what follows the cursor (D-38).
    public static func needsTrailingSpace(text: String, after: TextAfterCursor) -> Bool {
        guard case .known(let following) = after, let next = following.first, let last = text.last else { return false }
        if next.isWhitespace || next.isNewline || followingClosers.contains(next) { return false }
        if last.isWhitespace || last.isNewline || trailingOpeners.contains(last) { return false }
        return true
    }
}
