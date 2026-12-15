import Foundation

/// What the dictionary did in one dictation (#109): how often each word came out as a whole word and how often
/// each replacement was applied, by the keys of `DictionaryUsage`. Never any dictated text.
public struct DictionaryHits: Equatable, Sendable {
    public var terms: [String: Int] = [:]
    public var replacements: [String: Int] = [:]

    public init() {}

    public var isEmpty: Bool { terms.isEmpty && replacements.isEmpty }
}

/// How often and when last each dictionary entry was used (#109, D-53). Only entry keys, counts and dates;
/// kept on this Mac, also when the dictionary is in a shared folder.
public struct DictionaryUsage: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var count: Int
        public var lastUsed: Date

        public init(count: Int, lastUsed: Date) {
            self.count = count
            self.lastUsed = lastUsed
        }
    }

    private(set) var terms: [String: Entry] = [:]
    private(set) var replacements: [String: Entry] = [:]

    public init() {}

    public var isEmpty: Bool { terms.isEmpty && replacements.isEmpty }

    /// How many entries have a counter, for a test session's step log.
    public var storedEntries: Int { terms.count + replacements.count }

    /// Words are kept once whatever their case, as `UserDictionary.parse` keeps them.
    public static func termKey(_ term: String) -> String { term.lowercased() }

    /// The spoken side whatever its case, and the written side exactly: a changed written side is a new entry.
    public static func replacementKey(_ rule: DictionaryReplacement) -> String {
        rule.pattern.lowercased() + "\u{1F}" + rule.replacement
    }

    public func entry(forTerm term: String) -> Entry? { terms[Self.termKey(term)] }
    public func entry(for rule: DictionaryReplacement) -> Entry? { replacements[Self.replacementKey(rule)] }

    public mutating func record(_ hits: DictionaryHits, at date: Date = Date()) {
        Self.add(hits.terms, to: &terms, at: date)
        Self.add(hits.replacements, to: &replacements, at: date)
    }

    /// Drops the counters of entries no longer in `dictionary`; one added again starts at 0.
    public mutating func prune(keeping dictionary: UserDictionary) {
        let termKeys = Set(dictionary.terms.map(Self.termKey))
        let ruleKeys = Set(dictionary.replacements.map(Self.replacementKey))
        terms = terms.filter { termKeys.contains($0.key) }
        replacements = replacements.filter { ruleKeys.contains($0.key) }
    }

    /// The counters of these entries, kept with a removal so Undo can put them back (#216, D-114).
    public func counters(of removed: [DictionaryEntry]) -> DictionaryUsage {
        var kept = DictionaryUsage()
        for entry in removed {
            switch entry {
            case .term(let term):
                let key = Self.termKey(term)
                kept.terms[key] = terms[key]
            case .replacement(let rule):
                let key = Self.replacementKey(rule)
                kept.replacements[key] = replacements[key]
            case .snippet: break
            }
        }
        return kept
    }

    /// Puts kept counters back; one that counted meanwhile stays as it is.
    public mutating func restore(_ kept: DictionaryUsage) {
        terms.merge(kept.terms) { now, _ in now }
        replacements.merge(kept.replacements) { now, _ in now }
    }

    private static func add(_ counts: [String: Int], to entries: inout [String: Entry], at date: Date) {
        for (key, count) in counts where count > 0 {
            if var entry = entries[key] {
                entry.count += count
                entry.lastUsed = max(entry.lastUsed, date)
                entries[key] = entry
            } else {
                entries[key] = Entry(count: count, lastUsed: date)
            }
        }
    }
}
