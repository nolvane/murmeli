import Foundation
import MurmeliKit

/// Words from corrections (#77, D-41): counts the corrections the watcher finds and adds a word to the
/// dictionary the second time the same correction is seen. What it keeps (word pairs, removed words, the
/// AI marks) is in `Corrections.json` in Murmeli's own folder; nothing else of the field is ever kept.
@MainActor
final class CorrectionStore: ObservableObject {
    @Published private(set) var learning: CorrectionLearning

    private let fileURL: URL
    private let dictionaryStore: DictionaryStore
    /// Entries waiting for the dictation in progress to end, so the file isn't written during one.
    private var waiting: [(entry: DictionaryEntry, pair: CorrectionPair)] = []

    init(dictionaryStore: DictionaryStore,
         fileURL: URL = AppInfo.supportDirectory.appendingPathComponent("Corrections.json")) {
        self.dictionaryStore = dictionaryStore
        self.fileURL = fileURL
        learning = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(CorrectionLearning.self, from: $0) }
            ?? CorrectionLearning()
        learning.prune(now: Date())
        learning.forgetMissing(in: dictionaryStore.dictionary)
    }

    /// For previews and the UI checks: a file in a temporary folder, optionally with entries marked as added.
    static func throwaway(dictionaryStore: DictionaryStore, added: [DictionaryEntry] = [],
                          seen: Bool = true) -> CorrectionStore {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-corrections-\(UUID().uuidString).json")
        let store = CorrectionStore(dictionaryStore: dictionaryStore, fileURL: url)
        for entry in added {
            store.learning.markAdded(entry, pair: CorrectionPair(wrong: "", right: ""))
        }
        if seen { store.learning.markSeen() }
        return store
    }

    func isAdded(_ entry: DictionaryEntry) -> Bool { learning.isAdded(entry) }

    /// Counts a correction. The spell checker runs on its own queue (`ScreenWords.queue`), never here.
    func record(_ pair: CorrectionPair, spokenLanguages: [String], dictationRunning: Bool) async {
        var copy = learning
        let dictionary = dictionaryStore.dictionary
        let isKnownWord = ScreenWords.knownWordCheck(spokenLanguages: spokenLanguages)
        let (entry, updated) = await Task.detached { () -> (DictionaryEntry?, CorrectionLearning) in
            let entry = copy.record(pair, now: Date(), dictionary: dictionary, isKnownWord: isKnownWord)
            return (entry, copy)
        }.value
        learning = updated
        if let entry {
            waiting.append((entry, pair))
            if !dictationRunning { addWaiting() }
        }
        save()
        Log.app.info("Correction counted (\(self.learning.pending.count) waiting for a second time)")
    }

    /// Adds the entries found while a dictation ran, once it is over.
    func addWaiting() {
        guard !waiting.isEmpty else { return }
        let entries = waiting
        waiting = []
        for (entry, pair) in entries {
            do {
                try dictionaryStore.add(entry)
                learning.markAdded(entry, pair: pair)
                Log.app.info("Word added from corrections")
            } catch {
                // Stays counted: the next time the same correction is seen, it is tried again.
                Log.app.error("Could not add a word from corrections: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
        save()
    }

    /// You removed an entry Murmeli added: from the dictionary, and it isn't added again for 30 days.
    func remove(_ entry: DictionaryEntry) throws {
        try dictionaryStore.remove(entry)
        learning.removedByUser(entry, now: Date())
        save()
    }

    func markSeen() {
        guard learning.unseen > 0 else { return }
        learning.markSeen()
        save()
    }

    /// Entries changed or removed in the file lose their mark.
    func dictionaryChanged(_ dictionary: UserDictionary) {
        let before = learning
        learning.forgetMissing(in: dictionary)
        if learning != before { save() }
    }

    /// Turning the setting off forgets the corrections seen once; added words stay in the dictionary.
    func forgetPending() {
        var kept = CorrectionLearning()
        for mark in learning.added { kept.restore(mark) }
        learning = kept
        save()
    }

    private func save() {
        do {
            if learning.isEmpty {
                try? FileManager.default.removeItem(at: fileURL)
                return
            }
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(learning).write(to: fileURL, options: .atomic)
        } catch {
            Log.app.error("Could not save corrections: \(error.localizedDescription, privacy: .public)")
        }
    }
}
