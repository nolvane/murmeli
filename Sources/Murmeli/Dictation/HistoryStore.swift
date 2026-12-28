import AppKit
import Foundation
import MurmeliKit

/// Keeps the dictation history in `~/Library/Application Support/Murmeli/History/History.json`.
///
/// The folder is left out of Time Machine backups so a dictation is really gone once its time is up,
/// and the file is readable only by you. Old entries are removed when you dictate, when the setting
/// changes and every few minutes in between.
@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var history = DictationHistory()

    var retention: HistoryRetention {
        didSet {
            guard retention != oldValue else { return }
            pruneAndSave()
        }
    }

    private let fileURL: URL?
    private var timer: Timer?
    private let writeQueue = DispatchQueue(label: "murmeli.history", qos: .utility)

    /// `directory: nil` keeps the history in memory only (previews).
    init(retention: HistoryRetention, directory: URL? = AppInfo.supportDirectory.appendingPathComponent("History")) {
        self.retention = retention
        if let directory {
            fileURL = directory.appendingPathComponent("History.json")
            Self.prepare(directory)
            if let data = try? Data(contentsOf: directory.appendingPathComponent("History.json")),
               let saved = try? JSONDecoder.history.decode(DictationHistory.self, from: data) {
                history = saved
            }
        } else {
            fileURL = nil
        }
        pruneAndSave()
        timer = Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pruneAndSave() }
        }
    }

    var isOn: Bool { retention != .off }

    /// Told which entries are gone, by hand or because their time was up, `nil` when the history was cleared (#76, D-154).
    var onRemove: ((Set<DictationHistory.Entry.ID>?) -> Void)?

    /// Returns the new entry's ID, `nil` when the history is off.
    @discardableResult
    func add(_ text: String, appName: String?, appBundleID: String? = nil, verbatim: Bool = false,
             translation: DictationHistory.Translation? = nil)
        -> DictationHistory.Entry.ID? {
        guard isOn else { return nil }
        let before = history.entries
        let id = history.add(text, appName: appName, appBundleID: appBundleID, verbatim: verbatim,
                             translation: translation, retention: retention)
        save()
        tellRemoved(since: before)
        return id
    }

    func remove(_ id: DictationHistory.Entry.ID) {
        history.remove(id: id)
        save()
        onRemove?([id])
    }

    /// Undo after `remove` (#216, D-114): the dictation was out of the file at once and comes back from memory, in its old place,
    /// unless its time is up or the history is off. Returns whether it is back.
    @discardableResult
    func restore(_ entry: DictationHistory.Entry) -> Bool {
        let before = history.entries
        guard history.restore(entry, retention: retention) else { return false }
        save()
        tellRemoved(since: before)
        return true
    }

    /// Waits for the file: a dictation deleted right before quitting is really gone.
    func finishWriting() { writeQueue.sync {} }

    func clear() {
        history.removeAll()
        save()
        onRemove?(nil)
    }

    /// Only for `render-previews`.
    func showForPreview(_ history: DictationHistory) {
        self.history = history
    }

    private func pruneAndSave() {
        let before = history.entries
        if history.prune(retention: retention) || retention == .off { save() }
        tellRemoved(since: before)
    }

    /// A dictation whose time is up is gone everywhere, also from "Copy last dictation" and "Paste last dictation".
    private func tellRemoved(since before: [DictationHistory.Entry]) {
        let removed = Set(before.map(\.id)).subtracting(history.entries.map(\.id))
        if !removed.isEmpty { onRemove?(removed) }
    }

    private func save() {
        guard let fileURL else { return }
        if history.entries.isEmpty {
            writeQueue.async { try? FileManager.default.removeItem(at: fileURL) }
            return
        }
        guard let data = try? JSONEncoder.history.encode(history) else { return }
        writeQueue.async {
            do {
                try data.write(to: fileURL, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            } catch {
                Log.app.error("Could not save the history: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func prepare(_ directory: URL) {
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

private extension JSONEncoder {
    static var history: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var history: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
