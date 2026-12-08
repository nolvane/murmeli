import Foundation
import MurmeliKit

/// The rewriting model on disk (#38, D-30): downloaded only when you turn rewriting on and confirm the size,
/// into Murmeli's own Models folder (D-15), checked against its SHA-256 before it is used.
@MainActor
final class RewriteModel: ObservableObject {

    enum State: Equatable {
        case absent
        case downloading(Double)
        case verifying
        case ready
        case failed
    }

    @Published private(set) var state: State

    let file = ModelFile.rewriting
    let url: URL
    private var task: URLSessionDownloadTask?
    private var progressObservation: NSKeyValueObservation?

    /// Below this much memory the 3 GB of the model may slow the Mac down; Settings says so.
    static let comfortableMemory: UInt64 = 16 << 30

    var isReady: Bool { state == .ready }
    var hasComfortableMemory: Bool {
        previewComfortableMemory ?? (ProcessInfo.processInfo.physicalMemory >= Self.comfortableMemory)
    }
    /// Set by previews to show the low-memory warning on any Mac (#81).
    var previewComfortableMemory: Bool?

    init(folder: URL? = nil) {
        url = (folder ?? TranscriptionEngine.modelsDirectory).appendingPathComponent(ModelFile.rewriting.name)
        state = ModelFile.rewriting.isInPlace(at: url) ? .ready : .absent
    }

    /// A state to show in previews, without a file or a download.
    func showForPreview(_ state: State) {
        isPreview = true
        self.state = state
    }

    private var isPreview = false

    /// Starts the download; only called from the button that confirmed the size.
    func download() {
        guard task == nil, state != .ready else { return }
        state = .downloading(0)
        let destination = url
        let file = file
        let task = URLSession.shared.downloadTask(with: file.url) { [weak self] location, response, error in
            // The temporary file is gone when this returns, so it is moved first, then checked off the main thread.
            if error == nil { Task { @MainActor in self?.state = .verifying } }
            let outcome = Self.place(location: location, response: response, error: error, file: file,
                                     destination: destination)
            Task { @MainActor in self?.finish(outcome) }
        }
        progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in
                guard let self, case .downloading = self.state else { return }
                self.state = .downloading(fraction)
            }
        }
        self.task = task
        task.resume()
    }

    func cancelDownload() {
        task?.cancel()
        reset(to: .absent)
    }

    /// After a failed rewrite, when Settings → Rewriting appears and at the key press (#83): a file removed
    /// outside Murmeli shows as not downloaded again, so no dictation tries it any more and Settings offers
    /// the download. One size check, no read.
    func checkFile() {
        guard !isPreview, state == .ready, !file.isInPlace(at: url) else { return }
        Log.engine.info("Rewriting model file missing")
        state = .absent
    }

    /// Deletes the model file (2.7 GB).
    func remove() {
        cancelDownload()
        try? FileManager.default.removeItem(at: url)
        state = .absent
    }

    private func finish(_ outcome: Result<Void, Error>?) {
        guard task != nil else { return }
        switch outcome {
        case .success:
            Log.engine.info("Rewriting model downloaded and checked")
            reset(to: .ready)
        case .failure(let error):
            Log.engine.error("Rewriting model download failed: \(error.localizedDescription, privacy: .public)")
            reset(to: .failed)
        case nil:
            reset(to: .absent)
        }
    }

    private func reset(to state: State) {
        progressObservation = nil
        task = nil
        self.state = state
    }

    /// `nil` when the download was cancelled.
    private nonisolated static func place(location: URL?, response: URLResponse?, error: Error?, file: ModelFile,
                                          destination: URL) -> Result<Void, Error>? {
        if let error = error as? URLError, error.code == .cancelled { return nil }
        if let error { return .failure(error) }
        guard let location, (response as? HTTPURLResponse)?.statusCode == 200 else {
            return .failure(URLError(.badServerResponse))
        }
        let partial = destination.appendingPathExtension("partial")
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: partial)
            try FileManager.default.moveItem(at: location, to: partial)
            try file.verify(partial)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: partial, to: destination)
            return .success(())
        } catch {
            try? FileManager.default.removeItem(at: partial)
            return .failure(error)
        }
    }
}
