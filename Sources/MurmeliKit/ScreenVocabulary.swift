import Foundation

/// Picks the words of the focused window worth boosting for one dictation (#37, D-27): only words that
/// look special, the way names, products and technical terms do, because every extra term is a chance
/// for the rescorer to replace a word you said correctly (D-3). The text never leaves memory.
public enum ScreenVocabulary {

    /// At most this many words per dictation (owner's decision on #37).
    public static let limit = 100

    /// Why a word was taken, best first.
    enum Kind: Int, Comparable {
        /// A capital inside (`iPhone`, `FluidAudio`) or all capitals (`QVX`).
        case shape
        /// Capitalized and unknown to the spell checker, or tagged as a name (`Brönnimann`, `Siobhan`).
        case name
        /// A capitalized known word directly followed by a version number (`Haiku 5.5`, `Windows 11`), owner's
        /// decision B on #104. Known German nouns are not left out: "Haiku" is one. A page reference ("Seite 5")
        /// can be taken too; the known-word undo keeps a clearly spoken word (D-27).
        case versioned
        /// Letters and digits (`GPT4o`); last, because calendars and tables are full of `10am` or `3rd`.
        case digits

        static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// The boost words in `text`, best first.
    /// - Parameters:
    ///   - dictionary: Words already boosted from the dictionary; left out.
    ///   - isKnownWord: Whether the spell checker knows a word in one of the spoken languages.
    ///   - names: Words macOS's language tagger marked as part of a person, place or organization name.
    ///   - isKnownNoun: Whether a capitalized word is a known word of a spoken language that capitalizes its
    ///     nouns (German), so `Frau` or `Firma` next to a name is not taken for one.
    public static func candidates(in text: String, dictionary: [String] = [],
                                  isKnownWord: (String) -> Bool, names: Set<String> = [],
                                  isKnownNoun: (String) -> Bool = { _ in false },
                                  limit: Int = limit) -> [String] {
        let excluded = Set(dictionary.map { $0.lowercased() })
        let versioned = versionedWords(in: text)
        var found: [String: (word: String, kind: Kind, count: Int, first: Int)] = [:]
        var verdicts: [String: Kind?] = [:]
        for (index, word) in words(in: text).enumerated() {
            let key = word.lowercased()
            guard !excluded.contains(key) else { continue }
            if var entry = found[key] {
                entry.count += 1
                found[key] = entry
                continue
            }
            let kind: Kind?
            if let known = verdicts[word] {
                kind = known
            } else {
                kind = Self.kind(of: word, isKnownWord: isKnownWord, names: names, isKnownNoun: isKnownNoun)
                    ?? (versioned.contains(word) ? .versioned : nil)
                verdicts[word] = kind
            }
            guard let kind else { continue }
            found[key] = (word, kind, 1, index)
        }
        return found.values
            .sorted { a, b in
                if a.kind != b.kind { return a.kind < b.kind }
                if a.count != b.count { return a.count > b.count }
                return a.first < b.first
            }
            .prefix(limit)
            .map(\.word)
    }

    /// The words of the focused window first, then those of the other windows on screen that are not among
    /// them, together at most `limit` (#104: the window you dictate into ranks first).
    public static func combined(focused: [String], others: [String], limit: Int = limit) -> [String] {
        var result = Array(focused.prefix(limit))
        var seen = Set(result.map { $0.lowercased() })
        for word in others where result.count < limit && seen.insert(word.lowercased()).inserted {
            result.append(word)
        }
        return result
    }

    /// Capitalized words (no digit, a small letter after the first) directly followed by a version number
    /// (up to three digits, then dot parts: `5.5`, `11`, `3.11.2`; not an order number such as `4711-0815`),
    /// with spaces only between them: a line break separates two elements of a window, such as a heading and
    /// a badge (#104).
    static func versionedWords(in text: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?<![\p{L}\p{N}])(\p{Lu}\p{Ll}[\p{L}]*)[ \t\u00A0]+\d{1,3}(?:\.\d+)*(?![\p{L}\p{N}]|[.\-/]\d)"#)
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var words = Set<String>()
        for match in regex.matches(in: text, range: range) {
            if let word = Range(match.range(at: 1), in: text) { words.insert(String(text[word])) }
        }
        return words
    }

    /// The words of a text: letters and digits, with `-`, `.`, `'` and `’` kept between them
    /// (`Hans-Peter`, `Node.js`, `O’Brien`), 3 characters or more.
    public static func words(in text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var pendingJoiner: Character?
        func flush() {
            if current.count >= 3 { result.append(current) }
            current = ""
            pendingJoiner = nil
        }
        for character in text {
            if character.isLetter || character.isNumber {
                if let joiner = pendingJoiner {
                    current.append(joiner)
                    pendingJoiner = nil
                }
                current.append(character)
            } else if !current.isEmpty, pendingJoiner == nil, "-.'’".contains(character) {
                pendingJoiner = character
            } else {
                flush()
            }
        }
        flush()
        return result
    }

    static func kind(of word: String, isKnownWord: (String) -> Bool, names: Set<String>,
                     isKnownNoun: (String) -> Bool = { _ in false }) -> Kind? {
        guard !looksSecret(word) else { return nil }
        let letters = word.filter(\.isLetter)
        guard !letters.isEmpty else { return nil }
        let hasDigit = word.contains(where: \.isNumber)
        let hasLower = letters.contains(where: \.isLowercase)
        let hasUpper = letters.contains(where: \.isUppercase)

        if hasDigit { return .digits }
        if hasCapitalInside(word) { return .shape }
        if hasUpper, !hasLower {
            // An abbreviation, not an ordinary word in capitals (a heading such as "SETTINGS").
            guard letters.count >= 2 else { return nil }
            return known(word.lowercased(), isKnownWord) || known(word.prefix(1) + word.dropFirst().lowercased(), isKnownWord)
                ? nil : .shape
        }
        guard let first = word.first, first.isUppercase else { return nil }
        if !known(word, isKnownWord) { return .name }
        // A name the spell checker knows (`Siobhan`): taken when the tagger says it is a name, unless it is
        // an ordinary word written small (`von`) or a noun (`Frau`, `Firma`), which the tagger also marks.
        if names.contains(word), !isKnownWord(word.lowercased()), !isKnownNoun(word) { return .name }
        return nil
    }

    /// A capital right after a small letter: `iPhone`, `McKinsey`, `FluidAudio`, not `E-Mail`.
    static func hasCapitalInside(_ word: String) -> Bool {
        var previous: Character?
        for character in word {
            if character.isUppercase, let previous, previous.isLowercase { return true }
            previous = character
        }
        return false
    }

    /// Known to the spell checker: as written, in small letters (a word at a sentence start), in its ß form,
    /// so Swiss spelling (`Strasse`, `Grösse`) counts as known, or, for a hyphenated word, every part of
    /// two letters or more (`E-Mail`).
    static func known(_ word: String, _ isKnownWord: (String) -> Bool) -> Bool {
        func plain(_ word: String) -> Bool {
            if isKnownWord(word) || isKnownWord(word.lowercased()) { return true }
            guard word.contains("ss") else { return false }
            return isKnownWord(word.replacingOccurrences(of: "ss", with: "ß"))
        }
        if plain(word) { return true }
        let parts = word.split(separator: "-").map(String.init).filter { $0.count >= 2 }
        return word.contains("-") && !parts.isEmpty && parts.allSatisfy(plain)
    }

    /// Undoes replacements by screen words of words the spell checker knows: the model heard an ordinary
    /// word, and a similar name on screen ("Fraiday") must not replace it ("Friday"). Misheard names are
    /// rarely real words ("Quervex" → "Quorvex" stays). Replacements by dictionary words are never undone.
    /// - Parameters:
    ///   - replacements: The rescorer's applied replacements, in any order: what it heard (possibly with the
    ///     punctuation after it) and what it wrote.
    ///   - screenWords: The screen words of this dictation.
    public static func keepingKnownWords(in text: String, replacements: [(original: String, replacement: String)],
                                         screenWords: [String], dictionary: [String] = [],
                                         isKnownWord: (String) -> Bool) -> String {
        let screen = Set(screenWords.map { $0.lowercased() })
        let own = Set(dictionary.map { $0.lowercased() })
        var result = text
        /// Occurrences of a word that stay, so the next replacement by the same word looks past them.
        var kept: [String: Int] = [:]
        for (original, replacement) in replacements {
            let key = replacement.lowercased()
            guard screen.contains(key), !own.contains(key),
                  let range = wholeWord(replacement, in: result, skipping: kept[replacement, default: 0])
            else { continue }
            let isWordCharacter: (Character) -> Bool = { $0.isLetter || $0.isNumber }
            let heard = original.split(whereSeparator: { !isWordCharacter($0) && $0 != "'" && $0 != "’" })
                .map(String.init)
            guard !heard.isEmpty, heard.allSatisfy({ known($0, isKnownWord) }),
                  let first = original.firstIndex(where: isWordCharacter),
                  let last = original.lastIndex(where: isWordCharacter)
            else {
                kept[replacement, default: 0] += 1
                continue
            }
            result.replaceSubrange(range, with: original[first...last])
        }
        return result
    }

    /// The occurrence of `word` after the first `skipping` ones that is not part of a longer word.
    static func wholeWord(_ word: String, in text: String, skipping: Int) -> Range<String.Index>? {
        var from = text.startIndex
        var skipped = 0
        let isPart: (Character?) -> Bool = { $0.map { $0.isLetter || $0.isNumber } ?? false }
        while let range = text.range(of: word, range: from..<text.endIndex) {
            from = range.upperBound
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            guard !isPart(before), !isPart(after) else { continue }
            if skipped == skipping { return range }
            skipped += 1
        }
        return nil
    }

    /// Strings shaped like keys, tokens, IBANs or order numbers are never boosted: they must not end up
    /// in a word list, and nobody dictates them.
    public static func looksSecret(_ word: String) -> Bool {
        if word.count > 24 { return true }
        if word.filter(\.isNumber).count > 4 { return true }
        let folded = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let hasVowel = folded.contains { "aeiouy".contains($0) }
        if word.count >= 6, !hasVowel { return true }
        // Random-looking mixes of capitals, small letters and digits, such as API keys.
        let hasDigit = word.contains(where: \.isNumber)
        if hasDigit, word.count >= 10, word.contains(where: \.isUppercase), word.contains(where: \.isLowercase) {
            return true
        }
        return false
    }
}

/// Which parts of a window are never read for screen words (#37, D-27).
public enum ScreenTextPolicy {

    /// Apps whose windows show passwords as plain text once revealed: never read at all.
    public static let excludedApps: Set<String> = [
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
    ]

    /// Whether the window of an app may be read.
    public static func mayRead(bundleID: String?, ownBundleID: String?) -> Bool {
        guard let bundleID else { return true }
        if bundleID == ownBundleID { return false }
        return !excludedApps.contains(bundleID)
    }

    /// Secure text fields (passwords) and everything inside them are skipped.
    public static func isSecure(role: String?, subrole: String?) -> Bool {
        role == "AXSecureTextField" || subrole == "AXSecureTextField"
    }
}

/// The per-dictation result of reading the screen, kept only for the dictation it was made for (#37).
/// A result that arrives for an earlier dictation, or after the key was let go, is never used.
public struct DictationScoped<Value> {
    private var session: Int?
    private var value: Value?

    public init() {}

    /// Starts waiting for a value for this dictation; an older value is dropped.
    public mutating func begin(session: Int) {
        self.session = session
        value = nil
    }

    /// Keeps a value if it belongs to the dictation still waiting for it.
    public mutating func deliver(_ value: Value, session: Int) {
        guard self.session == session else { return }
        self.value = value
    }

    /// The value for this dictation if it is already there, and stops waiting either way.
    public mutating func take(session: Int) -> Value? {
        defer { clear() }
        guard self.session == session else { return nil }
        return value
    }

    public mutating func clear() {
        session = nil
        value = nil
    }
}

/// A window of the on-screen window list: its process, layer, opacity and frame (global, top-left origin).
public struct ScreenWindow: Equatable, Sendable {
    public var processID: Int32
    public var layer: Int
    public var alpha: Double
    public var frame: CGRect

    public init(processID: Int32, layer: Int = 0, alpha: Double = 1, frame: CGRect) {
        self.processID = processID
        self.layer = layer
        self.alpha = alpha
        self.frame = frame
    }
}

/// Which windows on screen words read besides the focused one (#104, owner's decision: the whole screen).
public enum ScreenWindows {

    /// Smaller windows (badges, floating buttons) are skipped.
    public static let minimumSide: CGFloat = 50

    /// The windows to read, front to back: normal windows (layer 0) that are not transparent, not tiny, of
    /// an app that may be read, and not covered completely by the windows in front of them.
    /// - Parameters:
    ///   - list: The on-screen windows of every display of the current desktop, front to back (minimized
    ///     windows and other desktops are not in it).
    ///   - mayRead: Whether a process may be read (not Murmeli, not a password app, D-27).
    public static func visible(_ list: [ScreenWindow], mayRead: (Int32) -> Bool) -> [ScreenWindow] {
        var result: [ScreenWindow] = []
        var inFront: [CGRect] = []
        for window in list {
            // Only normal windows hide others: the Dock and other system overlays (layer 20 and up) span the
            // whole screen while showing little.
            defer { if window.alpha > 0, window.layer == 0 { inFront.append(window.frame) } }
            guard window.layer == 0, window.alpha > 0,
                  window.frame.width >= minimumSide, window.frame.height >= minimumSide,
                  !isCovered(window.frame, by: inFront), mayRead(window.processID)
            else { continue }
            result.append(window)
        }
        return result
    }

    /// Whether every point of a grid over `frame` lies inside one of `rects`. A sample, not exact geometry:
    /// a strip narrower than a grid cell left visible counts as covered.
    static func isCovered(_ frame: CGRect, by rects: [CGRect], steps: Int = 8) -> Bool {
        guard !rects.isEmpty else { return false }
        for row in 0...steps {
            for column in 0...steps {
                let point = CGPoint(x: frame.minX + 1 + (frame.width - 2) * CGFloat(column) / CGFloat(steps),
                                    y: frame.minY + 1 + (frame.height - 2) * CGFloat(row) / CGFloat(steps))
                if !rects.contains(where: { $0.contains(point) }) { return false }
            }
        }
        return true
    }

    /// The indices of an app's Accessibility windows that are among its visible windows: not minimized, and
    /// with a frame within `tolerance` points of one of them. Each visible window matches one Accessibility
    /// window only, the first in the app's order (front to back): the hidden tabs of a tabbed window share
    /// its frame and are not read.
    public static func matching(_ windows: [(frame: CGRect, minimized: Bool)], visible: [CGRect],
                                tolerance: CGFloat = 2) -> [Int] {
        var left = visible
        return windows.indices.filter { index in
            let window = windows[index]
            guard !window.minimized, let match = left.firstIndex(where: { frame in
                abs(frame.minX - window.frame.minX) <= tolerance && abs(frame.minY - window.frame.minY) <= tolerance
                    && abs(frame.width - window.frame.width) <= tolerance
                    && abs(frame.height - window.frame.height) <= tolerance
            }) else { return false }
            left.remove(at: match)
            return true
        }
    }
}
