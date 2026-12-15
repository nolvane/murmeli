import Foundation

/// A fixed rewrite rule from the dictionary file: `what the model writes -> what you want`.
public struct DictionaryReplacement: Hashable, Sendable {
    public let pattern: String
    public let replacement: String

    public init(pattern: String, replacement: String) {
        self.pattern = pattern
        self.replacement = replacement
    }

    /// Replacements that produce a line break or tab act like voice commands
    /// ("next column -> \t"): punctuation the model put around the spoken command is dropped.
    public var isCommand: Bool {
        !replacement.isEmpty && replacement.allSatisfy { $0 == "\n" || $0 == "\t" }
    }
}

/// A stored text pasted when you say its trigger phrase on its own (#108, D-56): `my email => me@example.com`.
public struct DictionarySnippet: Hashable, Sendable {
    public let trigger: String
    public let text: String

    public init(trigger: String, text: String) {
        self.trigger = trigger
        self.text = text
    }
}

/// The parsed contents of the user's dictionary file.
///
/// File format, one entry per line:
/// - `Zürichsee` — a word or name the recognizer should prefer and spell exactly like this.
/// - `mac book -> MacBook` — a fixed replacement, applied after transcription.
/// - Lines starting with `#` are comments; blank lines are ignored.
/// - `my email => me@example.com` — a snippet: said on its own, the text is pasted as written (D-56).
/// - `# Murmeli pack: developer` — turns on a bundled vocabulary pack (#110, D-68); a comment to older versions.
/// - On the right side of `->` and `=>`, `\n` is a line break and `\t` a tab.
public struct UserDictionary: Equatable, Sendable {
    public var terms: [String]
    public var replacements: [DictionaryReplacement]
    /// Never boosted, neither the trigger nor the text (D-56).
    public var snippets: [DictionarySnippet]
    /// The ids of the vocabulary packs the file turns on, lowercased, in file order; unknown ids included (D-68).
    public var packs: [String]

    public init(terms: [String] = [], replacements: [DictionaryReplacement] = [], snippets: [DictionarySnippet] = [],
                packs: [String] = []) {
        self.terms = terms
        self.replacements = replacements
        self.snippets = snippets
        self.packs = packs
    }

    /// The words of the bundled packs that are on; ids this version doesn't know are ignored.
    public var packWords: [String] {
        packs.compactMap(VocabularyPack.bundled(id:)).flatMap(\.words)
    }

    public static let empty = UserDictionary()

    public var isEmpty: Bool { terms.isEmpty && replacements.isEmpty && snippets.isEmpty }

    /// Words worth boosting acoustically: the plain terms plus the written side of
    /// replacements that are real words (not commands, not empty).
    public var boostTerms: [String] {
        var seen = Set<String>()
        var result: [String] = []
        // Your own words first, so a pack word you also have keeps your spelling.
        let candidates = terms + replacements.filter { !$0.isCommand }.map(\.replacement) + packWords
        for candidate in candidates {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 3, seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// Spoken variants that should map to a boosted term, keyed by the term.
    public var aliasesByTerm: [String: [String]] {
        var result: [String: [String]] = [:]
        for rule in replacements where !rule.isCommand {
            let term = rule.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            result[term, default: []].append(rule.pattern)
        }
        return result
    }

    public static func parse(_ text: String) -> UserDictionary {
        var terms: [String] = []
        var replacements: [DictionaryReplacement] = []
        var snippets: [DictionarySnippet] = []
        var seenTerms = Set<String>()
        var seenTriggers = Set<String>()
        var packs: [String] = []

        for line in DictionaryFile.splitLines(text) {
            if let pack = VocabularyPack.id(fromLine: line.content) {
                if !packs.contains(pack) { packs.append(pack) }
                continue
            }
            switch entry(fromLine: line.content) {
            case .term(let term)?:
                if seenTerms.insert(term.lowercased()).inserted { terms.append(term) }
            case .replacement(let rule)?:
                replacements.append(rule)
            case .snippet(let snippet)?:
                // The first one counts, as for words.
                if seenTriggers.insert(snippet.trigger.lowercased()).inserted { snippets.append(snippet) }
            case nil:
                continue
            }
        }
        return UserDictionary(terms: terms, replacements: replacements, snippets: snippets, packs: packs)
    }

    /// The entry one line of the file holds, or nil for a comment, a blank line, or a rule or snippet without a
    /// left side or a snippet without text.
    public static func entry(fromLine rawLine: String) -> DictionaryEntry? {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") { return nil }

        let ruleArrow = line.range(of: "->") ?? line.range(of: "→")
        // A snippet only when `=>` comes first, so every rule written before snippets keeps its meaning (D-56).
        if let arrow = line.range(of: "=>"), ruleArrow.map({ arrow.lowerBound < $0.lowerBound }) ?? true {
            let trigger = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
            let text = unescape(line[arrow.upperBound...].trimmingCharacters(in: .whitespaces))
            guard !trigger.isEmpty, !text.isEmpty else { return nil }
            return .snippet(DictionarySnippet(trigger: trigger, text: text))
        }
        if let arrow = ruleArrow {
            let pattern = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
            let replacement = unescape(line[arrow.upperBound...].trimmingCharacters(in: .whitespaces))
            guard !pattern.isEmpty else { return nil }
            return .replacement(DictionaryReplacement(pattern: pattern, replacement: replacement))
        }
        return .term(line)
    }

    /// The right side of a rule as the file writes it: the inverse of `unescape`. A backslash is only
    /// doubled where `unescape` would read it as an escape, so `C:\\path` stays as written.
    public static func escape(_ value: String) -> String {
        var result = ""
        let characters = Array(value)
        for (index, character) in characters.enumerated() {
            switch character {
            case "\\":
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                result += next == "n" || next == "t" || next == "\\" ? "\\\\" : "\\"
            case "\t": result += "\\t"
            case _ where character.isNewline: result += "\\n"
            default: result.append(character)
            }
        }
        return result
    }

    public static func unescape(_ value: String) -> String {
        var result = ""
        var iterator = value.makeIterator()
        while let character = iterator.next() {
            guard character == "\\" else {
                result.append(character)
                continue
            }
            switch iterator.next() {
            case "n": result.append("\n")
            case "t": result.append("\t")
            case "\\": result.append("\\")
            case let other?: result.append("\\"); result.append(other)
            case nil: result.append("\\")
            }
        }
        return result
    }

    /// The text written to a new dictionary file.
    public static let template = """
        # Murmeli dictionary
        #
        # One entry per line. Lines starting with # are comments.
        # Murmeli reloads this file automatically when you save it.
        #
        # Words and names you use often. Murmeli listens for them and
        # spells them exactly as written here:
        #
        #   Kubernetes
        #   Zürichsee
        #
        # Fixed replacements: what the model writes -> what you want.
        # Use \\n for a line break and \\t for a tab:
        #
        #   mac book -> MacBook
        #   next column -> \\t
        #
        # Snippets: say the phrase on its own and Murmeli pastes the text
        # exactly as written. {date} and {time} become today's date and
        # the time:
        #
        #   my signature => Best regards\\nAlex Example
        #
        # Line and paragraph breaks need no entry: say "new line" or
        # "new paragraph" on its own. This also works in German
        # ("neue Zeile", "neuer Absatz"), French ("nouvelle ligne",
        # "nouveau paragraphe"), Italian ("nuova riga", "nuovo paragrafo")
        # and Spanish ("nueva línea", "nuevo párrafo").
        #
        # Spoken signs need no entry either: say "comma", "period",
        # "question mark", "exclamation mark" or "colon" on its own
        # ("Komma", "Fragezeichen", "virgule", "virgola", "coma").
        # For a numbered list, say "numbered list" on its own, then
        # "first", "second" … before each item.

        """
}

extension UserDictionary {
    /// Whether the dictionary has this entry as `DictionaryFile.restore` compares them (#216, D-114): a word in any case, a
    /// replacement by what it replaces, a snippet by its phrase.
    public func holds(_ entry: DictionaryEntry) -> Bool {
        switch entry {
        case .term(let term):
            terms.contains { $0.lowercased() == term.lowercased() }
        case .replacement(let rule):
            replacements.contains { $0.pattern.lowercased() == rule.pattern.lowercased() }
        case .snippet(let snippet):
            snippets.contains { $0.trigger.lowercased() == snippet.trigger.lowercased() }
        }
    }
}
