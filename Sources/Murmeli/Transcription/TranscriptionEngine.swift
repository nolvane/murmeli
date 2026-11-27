import FluidAudio
import Foundation
import MurmeliKit

enum EngineError: LocalizedError {
    case notReady

    var errorDescription: String? {
        switch self {
        case .notReady: return String(localized: "The speech model is not loaded yet.")
        }
    }
}

/// Owns the local speech model (Parakeet Ultra through FluidAudio) and the optional
/// vocabulary booster for dictionary words.
@MainActor
final class TranscriptionEngine: ObservableObject {

    enum State: Equatable {
        case idle
        case downloading(Double)
        case compiling
        case loading
        case ready
        case failed(String)
    }

    enum VocabularyState: Equatable {
        case off
        case loading
        case active(Int)
        case failed(String)
    }

    static let modelVersion: AsrModelVersion = .ultra

    /// Dictionary boosting tuned for dictation, where replacing a word you said correctly is worse
    /// than missing a dictionary word. FluidAudio's defaults favour recall: with them a dictionary
    /// entry "gemerged" turned a clearly spoken "geeignet" into "gemerged" and "mergen" into
    /// "gemerged". Now a term must be spelled at least 70 % like the word the model wrote, and the
    /// acoustic rescue of words that look nothing alike is off. Names the model nearly gets right
    /// ("Brönemann", "Weddenswil") are still corrected.
    static let boostingThresholds = VocabularyBoostingSession.Thresholds(minSimilarity: 0.7)
    static let boostingConfig = VocabularyRescorer.Config(spotterRescueEnabled: false)
    static let modelName = "Parakeet Ultra 0.6B"
    static var modelSummary: String { String(localized: "25 European languages, detected automatically") }

    @Published private(set) var state: State = .idle
    @Published private(set) var vocabularyState: VocabularyState = .off

    var isReady: Bool { state == .ready }

    static var modelDirectory: URL { AsrModels.defaultCacheDirectory(for: modelVersion) }

    static var isModelDownloaded: Bool {
        AsrModels.modelsExist(at: modelDirectory, version: modelVersion)
    }

    private var asr: AsrManager?
    private var ctcModels: CtcModels?
    private var booster: VocabularyBoostingSession?
    private var pendingDictionary: UserDictionary?
    private var queueTail: Task<Void, Never>?
    private var vocabularyTask: Task<Void, Never>?

    // MARK: - Loading

    /// Downloads the model on first use (~600 MB), compiles it for the Neural Engine and warms it up.
    func prepare() async {
        switch state {
        case .idle, .failed: break
        default: return
        }
        state = Self.isModelDownloaded ? .loading : .downloading(0)

        do {
            let started = Date()
            let models = try await AsrModels.downloadAndLoad(version: Self.modelVersion) { [weak self] progress in
                Task { @MainActor in self?.handle(progress) }
            }
            state = .loading
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)

            // The first inference pays for Neural Engine set-up; do it now, not on the first dictation.
            var decoderState = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
            _ = try? await manager.transcribe(
                [Float](repeating: 0, count: Int(AudioRecorder.sampleRate)), decoderState: &decoderState)

            asr = manager
            state = .ready
            Log.engine.info("Model ready after \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")

            if let pendingDictionary {
                self.pendingDictionary = nil
                updateVocabulary(pendingDictionary)
            }
        } catch {
            Log.engine.error("Model failed to load: \(error.localizedDescription, privacy: .public)")
            state = .failed(error.localizedDescription)
        }
    }

    private func handle(_ progress: DownloadProgress) {
        guard state != .ready else { return }
        switch progress.phase {
        case .listing:
            state = .downloading(0)
        case .downloading:
            state = .downloading(progress.fractionCompleted)
        case .compiling:
            state = .compiling
        }
    }

    /// Only for `render-previews`.
    func showStateForPreview(_ state: State) {
        self.state = state
    }

    // MARK: - Vocabulary

    /// Rebuilds the vocabulary booster from the dictionary. The small keyword model
    /// (Parakeet CTC 110M, ~100 MB) is only downloaded once the dictionary has words.
    func updateVocabulary(_ dictionary: UserDictionary) {
        guard isReady else {
            pendingDictionary = dictionary
            return
        }
        let terms = dictionary.boostTerms
        let aliases = dictionary.aliasesByTerm
        vocabularyTask?.cancel()

        guard !terms.isEmpty else {
            booster = nil
            vocabularyState = .off
            return
        }

        vocabularyState = .loading
        vocabularyTask = Task { [weak self] in
            guard let self else { return }
            do {
                let ctc: CtcModels
                if let ctcModels {
                    ctc = ctcModels
                } else {
                    ctc = try await CtcModels.downloadAndLoad(variant: .ctc110m)
                    ctcModels = ctc
                }
                let context = CustomVocabularyContext(terms: terms.map {
                    CustomVocabularyTerm(text: $0, aliases: aliases[$0])
                })
                let session = try await VocabularyBoostingSession(
                    vocabulary: context, ctcModels: ctc,
                    config: Self.boostingConfig, thresholds: Self.boostingThresholds)
                guard !Task.isCancelled else { return }
                booster = session
                vocabularyState = .active(session.vocabulary.terms.count)
                Log.engine.info("Vocabulary boosting active for \(session.vocabulary.terms.count) terms")
            } catch {
                guard !Task.isCancelled else { return }
                booster = nil
                vocabularyState = .failed(error.localizedDescription)
                Log.engine.error("Vocabulary boosting failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Transcription

    /// Transcribes 16 kHz mono audio. Calls run one after another, never interleaved.
    /// - Parameter boost: Rescore dictionary words with the keyword model (skipped for live previews).
    func transcribe(_ samples: [Float], boost: Bool) async throws -> String {
        guard let asr else { throw EngineError.notReady }
        let booster = boost ? self.booster : nil

        return try await serialized {
            var decoderState = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
            let result = try await asr.transcribe(samples, decoderState: &decoderState)
            guard let booster, let timings = result.tokenTimings, !timings.isEmpty else {
                return result.text
            }
            let rescored = await booster.rescore(text: result.text, tokenTimings: timings, audioSamples: samples)
            return rescored?.text ?? result.text
        }
    }

    private func serialized<T: Sendable>(_ operation: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = queueTail
        let task = Task { @MainActor () async throws -> T in
            await previous?.value
            return try await operation()
        }
        queueTail = Task { _ = try? await task.value }
        return try await task.value
    }
}
