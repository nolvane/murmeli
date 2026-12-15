import Foundation

/// A word or short name you corrected by hand right after dictating it: what was pasted and what you wrote
/// instead (#77, D-41). Only such pairs are ever kept, never the text around them.
public struct CorrectionPair: Codable, Hashable, Sendable {
    public let wrong: String
    public let right: String

    public init(wrong: String, right: String) {
        self.wrong = wrong
        self.right = right
    }
}

/// Finds a hand correction of a dictation by comparing the field as the paste left it with the field when
/// you left it (D-41). Conservative: one replaced word or short name inside the dictation, of similar
/// spelling, or nothing.
public enum CorrectionDetector {
    /// More words changed than this is a rewrite, not a correction.
    static let maxWords = 3
    /// Bigger changed stretches are given up rather than compared.
    static let maxTokens = 800
    /// How alike the two spellings must be (0…1, D-41).
    static let minSimilarity = 0.5

    /// - Parameters:
    ///   - expected: The field's text right after the paste (read before it, the selection replaced by the paste).
    ///   - actual: The field's text when the watch ended, from the same start.
    ///   - pasted: Where the paste is in `expected`, in UTF-16 units.
    ///   - dictated: The transcript before any rewriting: a corrected word must be one you said.
    public static func detect(expected: String, actual: String, pasted: Range<Int>, dictated: String) -> CorrectionPair? {
        let old = tokens(expected)
        let new = tokens(actual)
        let pastedTokens = old.indices.filter { pasted.contains(old[$0].start) }
        // A single pasted word has no context to tell a correction from new text (a chat field sent and emptied).
        guard pastedTokens.count >= 2 else { return nil }

        // Same words at both ends need no comparing.
        var head = 0
        while head < old.count, head < new.count, old[head].text == new[head].text { head += 1 }
        var tail = 0
        while tail < old.count - head, tail < new.count - head,
              old[old.count - 1 - tail].text == new[new.count - 1 - tail].text { tail += 1 }
        let oldMiddle = Array(old[head..<(old.count - tail)])
        let newMiddle = Array(new[head..<(new.count - tail)])
        guard oldMiddle.count <= maxTokens, newMiddle.count <= maxTokens else { return nil }

        let inPaste = { (index: Int) -> Bool in pasted.contains(old[index].start) }
        var found: (old: Range<Int>, new: Range<Int>)?
        for block in changes(oldMiddle.map(\.text), newMiddle.map(\.text)) {
            let oldRange = (block.old.lowerBound + head)..<(block.old.upperBound + head)
            let newRange = (block.new.lowerBound + head)..<(block.new.upperBound + head)
            let touches: Bool
            if oldRange.isEmpty {
                // An insertion counts when it lands between two pasted words.
                touches = oldRange.lowerBound > 0 && oldRange.lowerBound < old.count
                    && inPaste(oldRange.lowerBound - 1) && inPaste(oldRange.lowerBound)
            } else {
                touches = oldRange.contains(where: inPaste)
            }
            guard touches else { continue }
            // A second change inside the dictation, or one reaching out of it: no correction.
            guard found == nil, !oldRange.isEmpty, !newRange.isEmpty, oldRange.allSatisfy(inPaste),
                  oldRange.count <= maxWords, newRange.count <= maxWords
            else { return nil }
            found = (oldRange, newRange)
        }
        guard let found else { return nil }

        let pair = CorrectionPair(wrong: span(expected, old, found.old), right: span(actual, new, found.new))
        return isCorrection(pair, dictated: dictated) ? pair : nil
    }

    /// Whether a changed pair looks like a misheard word set right, not a change of grammar or meaning.
    static func isCorrection(_ pair: CorrectionPair, dictated: String) -> Bool {
        let wrong = fold(pair.wrong), right = fold(pair.right)
        guard wrong != right, pair.right.count <= 40 else { return false }
        let wrongJoined = wrong.replacingOccurrences(of: " ", with: "")
        let rightJoined = right.replacingOccurrences(of: " ", with: "")
        // An ending or a plural: one is the other with letters added.
        if wrongJoined != rightJoined, wrongJoined.hasPrefix(rightJoined) || rightJoined.hasPrefix(wrongJoined) {
            return false
        }
        guard similarity(wrongJoined, rightJoined) >= minSimilarity else { return false }
        guard !tokens(pair.right).contains(where: { ScreenVocabulary.looksSecret($0.text) }) else { return false }
        let said = Set(tokens(dictated).map { fold($0.text) })
        return tokens(pair.wrong).allSatisfy { said.contains(fold($0.text)) }
    }

    /// 1 for the same letters, 0 for nothing in common: one minus the edit distance over the longer length.
    public static func similarity(_ a: String, _ b: String) -> Double {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty || !b.isEmpty else { return 1 }
        var previous = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in stride(from: 1, through: b.count, by: 1) {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return 1 - Double(previous[b.count]) / Double(max(a.count, b.count))
    }

    /// Small letters without accents and punctuation, words separated by one space.
    static func fold(_ text: String) -> String {
        tokens(text).map { $0.text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber } }
            .joined(separator: " ")
    }

    struct Token: Equatable {
        let text: String
        /// UTF-16 offsets in the text.
        let start: Int
        let end: Int
    }

    /// Words: letters and digits, with `-`, `'`, `’` and `.` inside a word.
    static func tokens(_ text: String) -> [Token] {
        var result: [Token] = []
        let characters = Array(text)
        var offsets: [Int] = []
        var offset = 0
        for character in characters {
            offsets.append(offset)
            offset += character.utf16.count
        }
        offsets.append(offset)
        var index = 0
        while index < characters.count {
            guard characters[index].isLetter || characters[index].isNumber else { index += 1; continue }
            var end = index + 1
            while end < characters.count {
                let character = characters[end]
                if character.isLetter || character.isNumber { end += 1; continue }
                if "-'’.".contains(character), end + 1 < characters.count,
                   characters[end + 1].isLetter || characters[end + 1].isNumber { end += 2; continue }
                break
            }
            result.append(Token(text: String(characters[index..<end]), start: offsets[index], end: offsets[end]))
            index = end
        }
        return result
    }

    private static func span(_ text: String, _ tokens: [Token], _ range: Range<Int>) -> String {
        let units = Array(text.utf16)
        return String(utf16CodeUnits: Array(units[tokens[range.lowerBound].start..<tokens[range.upperBound - 1].end]),
                      count: tokens[range.upperBound - 1].end - tokens[range.lowerBound].start)
    }

    /// The stretches that differ between two word lists, by their longest common subsequence.
    static func changes(_ a: [String], _ b: [String]) -> [(old: Range<Int>, new: Range<Int>)] {
        let n = a.count, m = b.count
        var table = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var result: [(old: Range<Int>, new: Range<Int>)] = []
        var i = 0, j = 0, oldStart = 0, newStart = 0
        func flush() {
            if oldStart < i || newStart < j { result.append((oldStart..<i, newStart..<j)) }
        }
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] {
                flush()
                i += 1; j += 1
                oldStart = i; newStart = j
            } else if j < m, i == n || table[i][j + 1] >= table[i + 1][j] {
                j += 1
            } else {
                i += 1
            }
        }
        flush()
        return result
    }
}

/// What Murmeli remembers about your corrections, in `Corrections.json` in its own folder (D-41): word pairs
/// seen once (for 30 days), the right spellings you removed after they were added (for 30 days), and which
/// dictionary entries it added (their AI mark). Never any other text.
public struct CorrectionLearning: Codable, Equatable, Sendable {
    public struct Pending: Codable, Equatable, Sendable {
        public var pair: CorrectionPair
        public var count: Int
        public var firstSeen: Date
    }

    /// A dictionary entry Murmeli added: a word, or a rule's left side and right side.
    public struct Mark: Codable, Hashable, Sendable {
        public var term: String?
        public var pattern: String?
        public var replacement: String?

        init(_ entry: DictionaryEntry) {
            switch entry {
            case .term(let term): self.term = term.lowercased()
            case .replacement(let rule):
                pattern = rule.pattern.lowercased()
                replacement = rule.replacement.lowercased()
            case .snippet(let snippet):
                // Never added from corrections; a mark of its own kind that matches nothing Murmeli adds.
                pattern = "=> " + snippet.trigger.lowercased()
            }
        }
    }

    public struct Removed: Codable, Equatable, Sendable {
        public var right: String
        public var date: Date
    }

    public static let keepDays: TimeInterval = 30 * 86_400
    public static let maxPending = 200
    static let maxRemoved = 200
    static let maxAdded = 500
    /// At least this alike, a word in the dictionary is enough: boosting writes it (D-3, D-41).
    static let termSimilarity = 0.7

    public private(set) var pending: [Pending] = []
    public private(set) var added: [Mark] = []
    public private(set) var removed: [Removed] = []
    /// Entries added since you last opened the dictionary (the main window's Dictionary), for the menu line.
    public private(set) var unseen = 0

    public init() {}

    /// Counts a correction. Returns the entry to add the second time the same correction is seen, unless the
    /// right spelling is an ordinary word, already in the dictionary, or removed by you in the last 30 days.
    /// The pair stays counted until `markAdded`, so a failed add is tried again next time.
    /// - Parameter isKnownWord: Whether the spell checker knows a word in a spoken language.
    public mutating func record(_ pair: CorrectionPair, now: Date, dictionary: UserDictionary,
                                isKnownWord: (String) -> Bool) -> DictionaryEntry? {
        if case .add(let entry) = count(pair, now: now, dictionary: dictionary, isKnownWord: isKnownWord) { return entry }
        return nil
    }

    public enum Outcome: Equatable, Sendable {
        /// Not counted: an ordinary word, already in the dictionary, or removed lately.
        case ignored
        /// Counted, not the second time yet.
        case counted
        /// The second time: add this entry.
        case add(DictionaryEntry)
    }

    /// `record` with its outcome.
    public mutating func count(_ pair: CorrectionPair, now: Date, dictionary: UserDictionary,
                               isKnownWord: (String) -> Bool) -> Outcome {
        prune(now: now)
        let rightWords = CorrectionDetector.tokens(pair.right).map(\.text)
        guard !rightWords.isEmpty, !rightWords.allSatisfy({ isKnownWord($0.lowercased()) }) else { return .ignored }
        let right = pair.right.lowercased(), wrong = pair.wrong.lowercased()
        // A pack word counts as already in the dictionary (D-68).
        if (dictionary.terms + dictionary.packWords).contains(where: { $0.lowercased() == right })
            || dictionary.replacements.contains(where: { $0.replacement.lowercased() == right || $0.pattern.lowercased() == wrong }) {
            return .ignored
        }
        guard !removed.contains(where: { $0.right == right }) else { return .ignored }

        if let index = pending.firstIndex(where: { $0.pair.wrong.lowercased() == wrong && $0.pair.right == pair.right }) {
            pending[index].count += 1
            return .add(Self.entry(for: pair, isKnownWord: isKnownWord))
        }
        pending.append(Pending(pair: pair, count: 1, firstSeen: now))
        if pending.count > Self.maxPending { pending.removeFirst(pending.count - Self.maxPending) }
        return .counted
    }

    /// A word when the spellings are alike or the wrong one is an ordinary word (never replaced everywhere),
    /// else a replacement.
    static func entry(for pair: CorrectionPair, isKnownWord: (String) -> Bool) -> DictionaryEntry {
        let alike = CorrectionDetector.similarity(
            CorrectionDetector.fold(pair.wrong).replacingOccurrences(of: " ", with: ""),
            CorrectionDetector.fold(pair.right).replacingOccurrences(of: " ", with: ""))
        let wrongWords = CorrectionDetector.tokens(pair.wrong).map(\.text)
        let ordinary = wrongWords.allSatisfy { isKnownWord($0.lowercased()) || isKnownWord($0) }
        if alike >= termSimilarity || ordinary { return .term(pair.right) }
        return .replacement(DictionaryReplacement(pattern: pair.wrong, replacement: pair.right))
    }

    public mutating func markAdded(_ entry: DictionaryEntry, pair: CorrectionPair) {
        pending.removeAll { $0.pair.wrong.lowercased() == pair.wrong.lowercased() && $0.pair.right == pair.right }
        let mark = Mark(entry)
        if !added.contains(mark) { added.append(mark) }
        if added.count > Self.maxAdded { added.removeFirst(added.count - Self.maxAdded) }
        unseen += 1
    }

    public func isAdded(_ entry: DictionaryEntry) -> Bool {
        added.contains(Mark(entry))
    }

    /// You removed an entry Murmeli added: it isn't added again for 30 days.
    public mutating func removedByUser(_ entry: DictionaryEntry, now: Date) {
        let mark = Mark(entry)
        guard let index = added.firstIndex(of: mark) else { return }
        added.remove(at: index)
        let right: String
        switch entry {
        case .term(let term): right = term.lowercased()
        case .replacement(let rule): right = rule.replacement.lowercased()
        case .snippet: return
        }
        removed.append(Removed(right: right, date: now))
        if removed.count > Self.maxRemoved { removed.removeFirst(removed.count - Self.maxRemoved) }
    }

    /// Keeps an AI mark (when the pairs seen once are forgotten).
    public mutating func restore(_ mark: Mark) {
        if !added.contains(mark) { added.append(mark) }
    }

    /// Undo after `removedByUser` (#216, D-114): the entry has its mark again and may be added again.
    public mutating func undoRemoval(of entry: DictionaryEntry) {
        let mark = Mark(entry)
        restore(mark)
        guard let right = mark.replacement ?? mark.term else { return }
        removed.removeAll { $0.right == right }
    }

    public mutating func markSeen() {
        unseen = 0
    }

    /// Entries removed or changed in the file lose their mark.
    public mutating func forgetMissing(in dictionary: UserDictionary) {
        let present = Set(dictionary.terms.map { Mark(.term($0)) } + dictionary.replacements.map { Mark(.replacement($0)) })
        added.removeAll { !present.contains($0) }
        unseen = min(unseen, added.count)
    }

    /// Drops pairs and removals older than 30 days.
    public mutating func prune(now: Date) {
        pending.removeAll { now.timeIntervalSince($0.firstSeen) > Self.keepDays }
        removed.removeAll { now.timeIntervalSince($0.date) > Self.keepDays }
    }

    /// The words whose spell check `record` asks for, to check them once beforehand off the main thread.
    public static func wordsToCheck(_ pair: CorrectionPair) -> [String] {
        let words = CorrectionDetector.tokens(pair.right).map { $0.text.lowercased() }
            + CorrectionDetector.tokens(pair.wrong).flatMap { [$0.text, $0.text.lowercased()] }
        return Array(Set(words))
    }

    public var isEmpty: Bool { pending.isEmpty && added.isEmpty && removed.isEmpty }
}
