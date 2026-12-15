import Foundation
import MurmeliKit

/// Keeps the dictation statistics in `UserDefaults`, and how often each dictionary entry was used (#109, D-53).
/// Only counts and dates are stored, never text.
@MainActor
final class StatsStore: ObservableObject {
    private static let key = "stats"
    private static let usageKey = "dictionaryUsage"
    private let defaults: UserDefaults

    @Published private(set) var stats: DictationStats
    @Published private(set) var dictionaryUsage: DictionaryUsage

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stats = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(DictationStats.self, from: $0) } ?? DictationStats()
        dictionaryUsage = defaults.data(forKey: Self.usageKey)
            .flatMap { try? JSONDecoder().decode(DictionaryUsage.self, from: $0) } ?? DictionaryUsage()
    }

    func record(text: String, speakingSeconds: Double, dictionary hits: DictionaryHits = DictionaryHits()) {
        stats.record(text: text, speakingSeconds: speakingSeconds)
        save()
        if !hits.isEmpty {
            dictionaryUsage.record(hits)
            saveUsage()
        }
    }

    /// Drops the counters of entries no longer in the dictionary. Only after the dictionary file was really read
    /// (`DictionaryStore.onLoaded`), so a folder that can't be reached loses nothing.
    func pruneDictionaryUsage(keeping dictionary: UserDictionary) {
        let before = dictionaryUsage
        dictionaryUsage.prune(keeping: dictionary)
        if dictionaryUsage != before { saveUsage() }
    }

    /// Undo after a removal (#216, D-114): the entries have their counts and dates back.
    func restoreDictionaryUsage(_ kept: DictionaryUsage) {
        guard !kept.isEmpty else { return }
        dictionaryUsage.restore(kept)
        saveUsage()
    }

    /// "Reset statistics" starts the dictionary's counts from zero too (#109).
    func reset() {
        stats = DictationStats()
        save()
        dictionaryUsage = DictionaryUsage()
        saveUsage()
    }

    /// Only for `render-previews`.
    func showForPreview(_ stats: DictationStats) {
        self.stats = stats
    }

    /// Only for `render-previews` and the demo: made-up counts for the first entries, the others never used.
    func showDemoUsage(for dictionary: UserDictionary, now: Date = Date()) {
        var usage = DictionaryUsage()
        for (index, term) in dictionary.terms.prefix(3).enumerated() {
            var hits = DictionaryHits()
            hits.terms[DictionaryUsage.termKey(term)] = [14, 3, 1][index]
            usage.record(hits, at: now.addingTimeInterval(-Double(index * 4) * 86_400))
        }
        if let rule = dictionary.replacements.first {
            var hits = DictionaryHits()
            hits.replacements[DictionaryUsage.replacementKey(rule)] = 22
            usage.record(hits, at: now.addingTimeInterval(-86_400))
        }
        dictionaryUsage = usage
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stats) { defaults.set(data, forKey: Self.key) }
    }

    private func saveUsage() {
        if let data = try? JSONEncoder().encode(dictionaryUsage) { defaults.set(data, forKey: Self.usageKey) }
    }
}
