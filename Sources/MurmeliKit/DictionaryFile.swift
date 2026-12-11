import Foundation

/// One entry of the dictionary file: a word to listen for, a replacement rule or a snippet.
public enum DictionaryEntry: Hashable, Sendable {
    case term(String)
    case replacement(DictionaryReplacement)
    case snippet(DictionarySnippet)
}

/// The text of the dictionary file, edited line by line (D-18).
///
/// Adding appends a line; changing or removing an entry touches only its line. Comments, blank
/// lines, line endings and everything else written in a text editor stay as they are.
public struct DictionaryFile: Equatable, Sendable {

    /// A line without its line ending, and the ending it had ("" for a last line without one).
    public struct Line: Equatable, Sendable {
        public var content: String
        public var ending: String
    }

    public enum EditError: Error, Equatable, Sendable {
        /// No word, or no left side of a rule.
        case empty
        /// Starts with `#` or holds `->`, `→`, `=>` or a line break, which the file would read differently.
        case invalidCharacters
        /// The word is already in the dictionary (ignoring case).
        case duplicateTerm
        /// There is already a rule for this left side (ignoring case).
        case duplicateRule
        /// There is already a snippet for this phrase (ignoring case).
        case duplicateSnippet
        /// A snippet without text.
        case emptyText
        /// The entry is no longer in the file, for example after an edit in a text editor.
        case notFound
    }

    public private(set) var lines: [Line]

    public init(text: String) {
        lines = Self.splitLines(text)
    }

    public var text: String {
        lines.map { $0.content + $0.ending }.joined()
    }

    public var dictionary: UserDictionary {
        UserDictionary.parse(text)
    }

    public mutating func add(_ entry: DictionaryEntry) throws {
        append(try validated(entry, replacing: nil, in: dictionary))
    }

    /// What importing another dictionary file did (#110, D-57).
    public struct ImportResult: Equatable, Sendable {
        public var added: Int
        /// Already in the dictionary (ignoring case), or earlier in the imported file.
        public var duplicates: Int
        /// Entries the file could not hold as written.
        public var invalid: Int
        /// Vocabulary packs the imported file turns on that were not on here (D-68).
        public var packs: Int

        public init(added: Int, duplicates: Int, invalid: Int, packs: Int = 0) {
            self.added = added
            self.duplicates = duplicates
            self.invalid = invalid
            self.packs = packs
        }

        /// The imported text held no word, replacement, snippet or pack.
        public var isEmpty: Bool { added + duplicates + invalid + packs == 0 }
    }

    /// Adds every entry of another dictionary file's text, in its order, as `add` would one by one (#110, D-57).
    /// Comments and blank lines of that text are not taken over; an entry already here is skipped and the
    /// one here stays.
    public mutating func add(contentsOf other: String) -> ImportResult {
        var result = ImportResult(added: 0, duplicates: 0, invalid: 0)
        // Parsed once and kept up to date, so a large import doesn't parse the file once per entry.
        var current = dictionary
        // A byte order mark, as Windows editors write one, is not part of the first entry.
        let other = other.unicodeScalars.first == "\u{FEFF}" ? String(other.unicodeScalars.dropFirst()) : other
        for line in Self.splitLines(other) {
            // A pack line is taken over, so importing a file turns on its packs (D-68).
            if let pack = VocabularyPack.id(fromLine: line.content) {
                if current.packs.contains(pack) {
                    result.duplicates += 1
                } else {
                    // An id this version doesn't know is kept for a later one, but not counted as turned on.
                    addPack(pack)
                    current.packs.append(pack)
                    if VocabularyPack.bundled(id: pack) != nil { result.packs += 1 }
                }
                continue
            }
            guard let entry = UserDictionary.entry(fromLine: line.content) else { continue }
            do {
                let checked = try validated(entry, replacing: nil, in: current)
                append(checked)
                switch checked {
                case .term(let term): current.terms.append(term)
                case .replacement(let rule): current.replacements.append(rule)
                case .snippet(let snippet): current.snippets.append(snippet)
                }
                result.added += 1
            } catch EditError.duplicateTerm, EditError.duplicateRule, EditError.duplicateSnippet {
                result.duplicates += 1
            } catch {
                result.invalid += 1
            }
        }
        return result
    }

    private mutating func append(_ entry: DictionaryEntry) {
        appendLine(Self.line(for: entry))
    }

    private mutating func appendLine(_ content: String) {
        let ending = lines.first { !$0.ending.isEmpty }?.ending ?? "\n"
        if let last = lines.indices.last, lines[last].ending.isEmpty {
            lines[last].ending = ending
        }
        lines.append(Line(content: content, ending: ending))
    }

    /// Turns a vocabulary pack on with one line, unless it is on already (D-68).
    public mutating func addPack(_ id: String) {
        guard !lines.contains(where: { VocabularyPack.id(fromLine: $0.content) == id.lowercased() }) else { return }
        appendLine(VocabularyPack.line(for: id.lowercased()))
    }

    /// Turns a vocabulary pack off by removing its lines only; your own words stay, also ones the pack holds (D-68).
    public mutating func removePack(_ id: String) {
        lines.removeAll { VocabularyPack.id(fromLine: $0.content) == id.lowercased() }
    }

    /// Changes the first line holding `old`. Later spellings of the same word, which the dictionary
    /// ignores, go too, so they don't take its place.
    public mutating func replace(_ old: DictionaryEntry, with new: DictionaryEntry) throws {
        let found = indices(of: old)
        guard let first = found.first else { throw EditError.notFound }
        let new = try validated(new, replacing: old, in: dictionary)
        lines[first].content = Self.line(for: new)
        for index in found.dropFirst().reversed() { lines.remove(at: index) }
    }

    /// Removes the line holding `entry`, and for a word every other spelling of it.
    public mutating func remove(_ entry: DictionaryEntry) throws {
        let found = indices(of: entry)
        guard !found.isEmpty else { throw EditError.notFound }
        for index in found.reversed() { lines.remove(at: index) }
    }

    // MARK: - Lines

    /// Splits at every kind of line break the dictionary parser splits at, keeping each ending.
    static func splitLines(_ text: String) -> [Line] {
        var lines: [Line] = []
        var content = String.UnicodeScalarView()
        let scalars = Array(text.unicodeScalars)
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if CharacterSet.newlines.contains(scalar) {
                var ending = String(scalar)
                if scalar == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" {
                    ending = "\r\n"
                    index += 1
                }
                lines.append(Line(content: String(content), ending: ending))
                content = String.UnicodeScalarView()
            } else {
                content.append(scalar)
            }
            index += 1
        }
        if !content.isEmpty {
            lines.append(Line(content: String(content), ending: ""))
        }
        return lines
    }

    static func line(for entry: DictionaryEntry) -> String {
        switch entry {
        case .term(let term):
            return term
        case .replacement(let rule):
            let right = UserDictionary.escape(rule.replacement)
            return right.isEmpty ? "\(rule.pattern) ->" : "\(rule.pattern) -> \(right)"
        case .snippet(let snippet):
            return "\(snippet.trigger) => \(UserDictionary.escape(snippet.text))"
        }
    }

    private func indices(of entry: DictionaryEntry) -> [Int] {
        lines.indices.filter { index in
            switch (UserDictionary.entry(fromLine: lines[index].content), entry) {
            case (.term(let found)?, .term(let term)):
                return found.lowercased() == term.lowercased()
            case (.replacement(let found)?, .replacement(let rule)):
                return found == rule
            case (.snippet(let found)?, .snippet(let snippet)):
                // By phrase, as words: a later line with the same phrase, which the dictionary ignores, goes too.
                return found.trigger.lowercased() == snippet.trigger.lowercased()
            default:
                return false
            }
        }
    }

    // MARK: - Validation

    /// The entry as the file will hold it (trimmed like the parser trims), or why it can't be.
    private func validated(_ entry: DictionaryEntry, replacing old: DictionaryEntry?,
                           in current: UserDictionary) throws -> DictionaryEntry {
        switch entry {
        case .term(let raw):
            let term = raw.trimmingCharacters(in: .whitespaces)
            try Self.checkLeftSide(term)
            let isItself: Bool
            if case .term(let oldTerm)? = old { isItself = oldTerm.lowercased() == term.lowercased() } else { isItself = false }
            if !isItself, current.terms.contains(where: { $0.lowercased() == term.lowercased() }) {
                throw EditError.duplicateTerm
            }
            return .term(term)

        case .replacement(let rule):
            let pattern = rule.pattern.trimmingCharacters(in: .whitespaces)
            try Self.checkLeftSide(pattern)
            let isItself: Bool
            if case .replacement(let oldRule)? = old {
                isItself = oldRule.pattern.lowercased() == pattern.lowercased()
            } else {
                isItself = false
            }
            if !isItself, current.replacements.contains(where: { $0.pattern.lowercased() == pattern.lowercased() }) {
                throw EditError.duplicateRule
            }
            // Trim the right side as written to the file, where a line break or tab is already `\n`
            // or `\t`, so only spaces go.
            let right = UserDictionary.unescape(
                UserDictionary.escape(rule.replacement).trimmingCharacters(in: .whitespaces))
            return .replacement(DictionaryReplacement(pattern: pattern, replacement: right))

        case .snippet(let snippet):
            let trigger = snippet.trigger.trimmingCharacters(in: .whitespaces)
            try Self.checkLeftSide(trigger)
            let isItself: Bool
            if case .snippet(let oldSnippet)? = old {
                isItself = oldSnippet.trigger.lowercased() == trigger.lowercased()
            } else {
                isItself = false
            }
            if !isItself, current.snippets.contains(where: { $0.trigger.lowercased() == trigger.lowercased() }) {
                throw EditError.duplicateSnippet
            }
            // Trimmed at its ends as the file reads it back; line breaks inside stay.
            let text = UserDictionary.unescape(
                UserDictionary.escape(snippet.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    .trimmingCharacters(in: .whitespaces))
            guard !text.isEmpty else { throw EditError.emptyText }
            return .snippet(DictionarySnippet(trigger: trigger, text: text))
        }
    }

    private static func checkLeftSide(_ value: String) throws {
        guard !value.isEmpty else { throw EditError.empty }
        if value.hasPrefix("#") || value.contains("->") || value.contains("→") || value.contains("=>")
            || value.unicodeScalars.contains(where: CharacterSet.newlines.contains) {
            throw EditError.invalidCharacters
        }
    }
}
