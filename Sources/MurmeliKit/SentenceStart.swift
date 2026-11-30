import Foundation

/// What comes right before the cursor in the text field the dictation goes to.
public enum TextBeforeCursor: Equatable, Sendable {
    /// The app said: the last few characters before the cursor, empty at the start of the field.
    case known(String)
    /// The app doesn't say (many Electron apps, no Accessibility access).
    case unknown
}

/// Writes the first letter of a dictation as a capital when it starts a sentence (#16).
///
/// The speech model sees only the clip, not the text around the cursor, and writes a lowercase first
/// word now and then ("so", or after the context sentence of D-13). Only the first letter is ever
/// raised, never lowered, and words that are written in their own way stay as they are.
public enum SentenceStart {
    private static let sentenceEnds: Set<Character> = [".", "?", "!", "…"]
    /// Closing quotes and brackets that may follow a sentence end: `He said "yes." So`.
    private static let closers: Set<Character> = ["\"", "'", "”", "’", "»", "«", ")", "]"]
    /// Opening punctuation a sentence may start with: `¿qué`, `«so»`, `"so"`.
    private static let openers: Set<Character> = ["¿", "¡", "«", "»", "„", "“", "\"", "'", "‘", "(", "["]

    /// Whether a dictation after this text starts a sentence. Unknown text counts as a start: a
    /// dictation usually begins a sentence, and a capital mid-sentence is easier to spot than the reverse.
    public static func startsSentence(after context: TextBeforeCursor) -> Bool {
        guard case .known(let text) = context else { return true }
        var trimmed = Substring(text)
        while let last = trimmed.last, last == " " || last == "\t" || last == "\u{00A0}" {
            trimmed = trimmed.dropLast()
        }
        guard let last = trimmed.last else { return true }
        if last.isNewline { return true }
        while let end = trimmed.last, closers.contains(end) {
            trimmed = trimmed.dropLast()
        }
        guard let end = trimmed.last else { return false }
        return sentenceEnds.contains(end)
    }

    /// The text with the first letter of its first word as a capital, if that word is a plain
    /// lowercase word (letters and apostrophes, e.g. "so", "über", "c'est"). Leaves "iPhone",
    /// "www.murmeli.ch", "@alex", "3D" and text that starts with a number or symbol alone.
    public static func capitalize(_ text: String) -> String {
        var index = text.startIndex
        while index < text.endIndex, openers.contains(text[index]) {
            index = text.index(after: index)
        }
        guard index < text.endIndex, text[index].isLetter, text[index].isLowercase else { return text }
        let wordEnd = text[index...].firstIndex { $0.isWhitespace || $0.isNewline } ?? text.endIndex
        var word = text[index..<wordEnd]
        // Punctuation that ends the word ("so," "so." "so»") doesn't count against it.
        while let last = word.last, !last.isLetter {
            word = word.dropLast()
        }
        let apostrophes: Set<Character> = ["'", "’"]
        guard word.allSatisfy({ ($0.isLetter && $0.isLowercase) || apostrophes.contains($0) }) else { return text }
        let first = text[index]
        return text.replacingCharacters(in: index...index, with: String(first).uppercased())
    }
}

/// The end of Murmeli's own last paste, for apps that don't say what is before the cursor (#16).
/// Only its last character is kept, in memory. The owner clears it on anything you do in between
/// (a key, a click, another app), so it only stands for the cursor right after the paste.
public struct LastInsertion: Sendable {
    private var lastCharacter: Character?
    private var processID: Int32?

    public init() {}

    public mutating func remember(_ text: String, processID: Int32) {
        lastCharacter = text.last
        self.processID = lastCharacter == nil ? nil : processID
    }

    public mutating func forget() {
        lastCharacter = nil
        processID = nil
    }

    /// The text before the cursor in the app with this process, as far as the last paste tells.
    public func context(for processID: Int32) -> TextBeforeCursor {
        guard let lastCharacter, self.processID == processID else { return .unknown }
        return .known(String(lastCharacter))
    }
}

extension SmartSpacing {
    /// Whether a space has to go in front of the dictated text, given what is before the cursor.
    public static func needsLeadingSpace(after context: TextBeforeCursor, text: String) -> Bool {
        guard case .known(let before) = context else { return false }
        return needsLeadingSpace(previousCharacter: before.last, text: text)
    }
}
