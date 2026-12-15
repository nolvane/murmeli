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
    /// The file is written here, off the main thread, in order.
    private let fileQueue = DispatchQueue(label: "Murmeli.Corrections", qos: .utility)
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

    var hasWaiting: Bool { !waiting.isEmpty }

    /// Counts a correction. The spell checker runs on its own queue (`ScreenWords.queue`), never here; the
    /// count itself is applied to the current state on the main actor, so nothing changed meanwhile is lost.
    @discardableResult
    /// An entry to add waits for `addWaiting`, which the caller runs when no dictation is in progress.
    func record(_ pair: CorrectionPair, spokenLanguages: [String]) async -> CorrectionLearning.Outcome {
        let isKnownWord = ScreenWords.knownWordCheck(spokenLanguages: spokenLanguages)
        let words = CorrectionLearning.wordsToCheck(pair)
        let known = await Task.detached { Set(words.filter(isKnownWord)) }.value
        let outcome = learning.count(pair, now: Date(), dictionary: dictionaryStore.dictionary,
                                     isKnownWord: { known.contains($0) })
        if case .add(let entry) = outcome { waiting.append((entry, pair)) }
        if outcome != .ignored { save() }
        Log.app.info("Correction \(outcome == .ignored ? "ignored" : "counted", privacy: .public) (\(self.learning.pending.count) waiting for a second time)")
        return outcome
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

    /// You deleted entries: those Murmeli added aren't added again for 30 days (D-41). Returns these, for Undo.
    func remove(_ entries: [DictionaryEntry]) throws -> (removal: DictionaryFile.Removal, added: [DictionaryEntry]) {
        // Before the file changes: an entry gone from it loses its mark.
        let added = entries.filter { learning.isAdded($0) }
        let removal = try dictionaryStore.remove(entries)
        guard !added.isEmpty else { return (removal, []) }
        for entry in added {
            learning.undoRemoval(of: entry)
            learning.removedByUser(entry, now: Date())
        }
        save()
        return (removal, added)
    }

    /// Undo after `remove` (#216, D-114): the entries are back in the dictionary and get their mark back.
    func restored(_ added: [DictionaryEntry]) {
        guard !added.isEmpty else { return }
        for entry in added { learning.undoRemoval(of: entry) }
        learning.forgetMissing(in: dictionaryStore.dictionary)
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
        let url = fileURL
        let data = learning.isEmpty ? nil : try? JSONEncoder().encode(learning)
        fileQueue.async {
            do {
                guard let data else {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            } catch {
                Log.app.error("Could not save corrections: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
