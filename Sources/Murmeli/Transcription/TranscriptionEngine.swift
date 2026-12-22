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
    nonisolated static let modelName = "Parakeet Ultra 0.6B"

    @Published private(set) var state: State = .idle
    /// Whether the speech model's files are on disk, for Show in Finder in its menu. Kept here so Settings does
    /// not walk the model folder on every evaluation (#59).
    @Published private(set) var modelOnDisk = false
    @Published private(set) var vocabularyState: VocabularyState = .off

    var isReady: Bool { state == .ready }

    /// The speech models live with Murmeli's other files, in `~/Library/Application Support/Murmeli/Models`,
    /// so there is one folder to find or delete.
    static var modelsDirectory: URL {
        #if MURMELI_TEST_HOOKS
        // A test session's own folder (#93, D-43).
        if let folder = TestSession.modelsOverride { return folder }
        #endif
        return AppInfo.supportDirectory.appendingPathComponent("Models", isDirectory: true)
    }

    static var modelDirectory: URL {
        modelsDirectory.appendingPathComponent(
            AsrModels.defaultCacheDirectory(for: modelVersion).lastPathComponent, isDirectory: true)
    }

    /// The small keyword model for dictionary words.
    static var keywordModelDirectory: URL {
        modelsDirectory.appendingPathComponent(
            CtcModels.defaultCacheDirectory(for: .ctc110m).lastPathComponent, isDirectory: true)
    }

    /// The versions a new installation downloads, commits on Hugging Face (D-153). The speaker model's is FluidAudio's own.
    static let speechModelRevision = "95eaa59a39d4394f047a4dc5cce480388a60d1b6"
    static let keywordModelRevision = "accdafd8cf8a2ff1cabe3c11e54416b405d409aa"

    /// Before every load, since a model may have been deleted meanwhile.
    private static func fixRevisions() {
        ModelRegistry.revisionOverrides = [
            Repo.parakeetUltra.remotePath: ModelRevision.revision(pinned: speechModelRevision, in: modelDirectory),
            Repo.parakeetCtc110m.remotePath: ModelRevision.revision(pinned: keywordModelRevision, in: keywordModelDirectory),
        ]
    }

    static var isModelDownloaded: Bool {
        AsrModels.modelsExist(at: modelDirectory, version: modelVersion)
    }

    /// Earlier versions kept the models in FluidAudio's shared folder
    /// (`~/Library/Application Support/FluidAudio/Models`). Moves them over once, so nothing is downloaded
    /// again, and removes the shared folder if nothing else is left in it.
    static func moveModelsFromSharedFolder() {
        let moves = [
            (AsrModels.defaultCacheDirectory(for: modelVersion), modelDirectory),
            (CtcModels.defaultCacheDirectory(for: .ctc110m), keywordModelDirectory),
        ]
        for (old, new) in moves {
            do {
                if try FolderMigration.move(old, to: new) {
                    Log.engine.info("Moved \(old.lastPathComponent, privacy: .public) to Murmeli's folder")
                }
            } catch {
                Log.engine.error("Could not move \(old.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        let sharedModels = AsrModels.defaultCacheDirectory(for: modelVersion).deletingLastPathComponent()
        FolderMigration.removeIfEmpty([sharedModels, sharedModels.deletingLastPathComponent()])
    }

    private var asr: AsrManager?
    /// The keyword model, loaded once and shared by dictionary and screen words (#37).
    private var keywordModelTask: Task<CtcModels, Error>?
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
        // FluidAudio logs vocabulary terms and replacements below error level (warnings also to stderr);
        // with screen words those are words from other apps, which must never reach a log (#37, D-27).
        AppLogger.minimumLevel = .error
        #if MURMELI_TEST_HOOKS
        let testModels = TestSession.modelsOverride != nil
        // Only with its own model folder (#93): a mirror alone would fill the owner's folder.
        #else
        let testModels = false
        #endif
        // A test session's model folder never takes the owner's files from the shared folder (#93).
        if !testModels { Self.moveModelsFromSharedFolder() }
        // FluidAudio also takes the download address from the environment (REGISTRY_URL), which the
        // process that starts Murmeli could set. The models, the keyword model too, come from here only.
        ModelRegistry.baseURL = "https://huggingface.co"
        #if MURMELI_TEST_HOOKS
        // A test session with its own model folder downloads from the local mirror only, else from nowhere
        // (#93, D-43): it never falls back to the internet.
        if testModels {
            if let registry = TestSession.registry { ModelRegistry.baseURL = registry } else { ModelHub.offlineMode = true }
        }
        #endif
        Self.fixRevisions()
        modelOnDisk = Self.isModelDownloaded
        state = modelOnDisk ? .loading : .downloading(0)

        do {
            let started = Date()
            let models = try await AsrModels.downloadAndLoad(
                to: Self.modelDirectory, version: Self.modelVersion
            ) { [weak self] progress in
                Task { @MainActor in self?.handle(progress) }
            }
            modelOnDisk = true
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
            if wantsKeywordModel { _ = try? await keywordModel() }
        } catch {
            Log.engine.error("Model failed to load: \(error.localizedDescription, privacy: .public)")
            state = .failed(error.localizedDescription)
            // A model that downloaded but failed to load still has its files to show.
            modelOnDisk = Self.isModelDownloaded
        }
    }

    #if MURMELI_TEST_HOOKS
    /// Every progress report, for the test session's model lines (#93).
    var onTestProgress: ((DownloadProgress) -> Void)?
    #endif

    private func handle(_ progress: DownloadProgress) {
        #if MURMELI_TEST_HOOKS
        onTestProgress?(progress)
        #endif
        guard state != .ready else { return }
        switch progress.phase {
        case .listing:
            state = .downloading(0)
        case .downloading:
            state = .downloading(progress.fractionCompleted)
        case .compiling:
            state = .compiling
            modelOnDisk = true
        }
    }

    /// Checks again whether the model's folder is still there, for Settings (#83): its files may have been
    /// deleted while Murmeli runs, which nothing else notices until the next start. Only whether the folder
    /// exists, not the walk over every file that #59 took out of the pane; a folder with some files missing
    /// still counts as there. Previews keep the state they were given.
    func refreshModelOnDisk() {
        guard !isPreview, modelOnDisk else { return }
        if !FileManager.default.fileExists(atPath: Self.modelDirectory.path) {
            Log.engine.info("Speech model files deleted while running")
            modelOnDisk = false
        }
    }

    private var isPreview = false

    /// Only for `render-previews` and `demo check`. `filesDeleted` shows a ready model whose files were
    /// deleted while Murmeli runs (#83).
    func showStateForPreview(_ state: State, filesDeleted: Bool = false) {
        isPreview = true
        self.state = state
        switch state {
        case .idle, .downloading: modelOnDisk = false
        default: modelOnDisk = !filesDeleted
        }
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
        lastVocabularyTry = Date()
        vocabularyTask = Task { [weak self] in
            guard let self else { return }
            do {
                let ctc = try await keywordModel()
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

    /// When the word boost was last tried.
    private var lastVocabularyTry = Date.distantPast

    /// At a key press: a word boost that failed, for example without a connection, is tried again in the background, at most
    /// once a minute, so it comes back without a restart (#283, D-149).
    func retryVocabulary(_ dictionary: UserDictionary) {
        guard case .failed = vocabularyState,
              WordBoostRetry.isDue(failed: true, lastTry: lastVocabularyTry, now: Date()) else { return }
        updateVocabulary(dictionary)
    }

    /// Whether the keyword model is loaded, for the word boost line's status with screen words (Settings → Dictation).
    @Published private(set) var keywordModelReady = false

    /// Screen words need the keyword model even with an empty dictionary (#37): set while the setting is on,
    /// it loads the model in the background once the speech model is ready.
    var wantsKeywordModel = false {
        didSet {
            guard wantsKeywordModel, isReady else { return }
            Task { _ = try? await keywordModel() }
        }
    }

    /// The keyword model (Parakeet CTC 110M, ~100 MB), downloaded and loaded once. Only after `prepare()`
    /// set the download address; a failed load is tried again on the next call.
    private func keywordModel() async throws -> CtcModels {
        guard isReady else { throw EngineError.notReady }
        let task: Task<CtcModels, Error>
        if let keywordModelTask {
            task = keywordModelTask
        } else {
            Self.fixRevisions()
            task = Task { try await CtcModels.downloadAndLoad(to: Self.keywordModelDirectory, variant: .ctc110m) }
            keywordModelTask = task
        }
        do {
            let models = try await task.value
            keywordModelReady = true
            return models
        } catch {
            // Only the failed task is forgotten, never a newer one another caller started meanwhile.
            if keywordModelTask == task { keywordModelTask = nil }
            throw error
        }
    }

    /// Screen words get a stricter similarity floor than dictionary words, so a word you said correctly
    /// is harder to replace by something that was merely on screen (#37, D-27).
    static let screenWordSimilarity: Float = 0.75

    /// The booster of one dictation with the words on screen, and what it needs to undo a screen word that
    /// replaced a known word (`ScreenVocabulary.keepingKnownWords`).
    struct ScreenBoost: Sendable {
        let session: VocabularyBoostingSession
        let words: [String]
        let dictionaryTerms: [String]
        let isKnownWord: @Sendable (String) -> Bool
    }

    /// A booster for one dictation: the dictionary words plus the words on screen. `nil` without screen
    /// words, before the keyword model is there, or if it fails; the dictation then uses the dictionary
    /// booster. Logs counts and milliseconds only, never a word.
    func screenBooster(words: [String], dictionary: UserDictionary,
                       isKnownWord: @escaping @Sendable (String) -> Bool) async -> ScreenBoost? {
        guard !words.isEmpty, isReady else { return nil }
        let started = Date()
        do {
            let ctc = try await keywordModel()
            let aliases = dictionary.aliasesByTerm
            let terms = dictionary.boostTerms.map { CustomVocabularyTerm(text: $0, aliases: aliases[$0]) }
                + words.map { CustomVocabularyTerm(text: $0, minSimilarity: Self.screenWordSimilarity) }
            let session = try await VocabularyBoostingSession(
                vocabulary: CustomVocabularyContext(terms: terms), ctcModels: ctc,
                config: Self.boostingConfig, thresholds: Self.boostingThresholds)
            Log.engine.info(
                "Screen booster for \(words.count) words ready in \(Date().timeIntervalSince(started) * 1000, format: .fixed(precision: 0)) ms")
            return ScreenBoost(session: session, words: words, dictionaryTerms: dictionary.boostTerms,
                               isKnownWord: isKnownWord)
        } catch {
            Log.engine.error("Screen booster failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Transcription

    /// Transcribes 16 kHz mono audio. Calls run one after another, never interleaved.
    /// - Parameters:
    ///   - boost: Rescore dictionary words with the keyword model (skipped for live previews).
    ///   - screen: The booster of this dictation with the words on screen, used instead of the dictionary
    ///     booster when `boost` is on; a screen word that replaced a known word is undone.
    ///   - script: Hold the model to one alphabet, so a short word never comes out in Cyrillic or Greek
    ///     letters when you only speak languages written in Latin ones. The model cannot be held to one
    ///     language: FluidAudio's language hint filters by alphabet only.
    ///   - context: For a clip under three seconds, the language to give the model context in (see
    ///     `SpeechContext`): the clip is transcribed behind a short recorded sentence in that language,
    ///     and only the words after it are kept. If that loses the words, the plain result is used.
    ///   - plainFirst: Transcribe the short clip without the context sentence first, and keep that result when it has
    ///     three words or more (`SpeechContext.plainFirst`, #114, D-88).
    func transcribe(_ samples: [Float], boost: Bool, script: SpeechScript? = nil,
                    context: String? = nil, plainFirst: Bool = false, screen: ScreenBoost? = nil) async throws -> String {
        guard let asr else { throw EngineError.notReady }
        let screen = boost ? screen : nil
        let booster = boost ? (screen?.session ?? self.booster) : nil
        let hint = script.map(Self.languageHint(for:))
        var lead: [Float]?
        if samples.count < Int(Self.sampleRate * Self.contextMaximumSeconds), let context,
           let clip = await ContextClips.samples(for: context) {
            lead = clip + [Float](repeating: 0, count: Int(Self.sampleRate * 0.25))
        }

        return try await serialized {
            var text = ""
            var timings: [TokenTiming] = []
            // The clip without the sentence, once decoded, also serves as the fallback below.
            var plain: (text: String, timings: [TokenTiming])?
            if lead != nil, plainFirst {
                var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
                let result = try await asr.transcribe(samples, decoderState: &state, language: hint)
                plain = (result.text, result.tokenTimings ?? [])
                if SpeechContext.keepsPlain(result.text) {
                    text = result.text
                    timings = result.tokenTimings ?? []
                }
            }
            if text.isEmpty, let lead, let context {
                // The model stamps tokens up to about 0.2 s early, so the cut is made right after the last
                // token of the sentence itself (measured once per language), not at the end of the pause.
                let sentenceEnd = try await self.contextSentenceEnd(context, lead: lead, asr: asr, hint: hint)
                var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
                let primed = try await asr.transcribe(lead + samples, decoderState: &state, language: hint)
                let offset = Double(lead.count) / Self.sampleRate
                timings = (primed.tokenTimings ?? [])
                    .filter { $0.startTime > sentenceEnd + 0.04 }
                    .map { TokenTiming(token: $0.token, tokenId: $0.tokenId, startTime: max(0, $0.startTime - offset),
                                       endTime: max(0, $0.endTime - offset), confidence: $0.confidence) }
                // A sentence-final period stamped a little late stays behind; drop it.
                while let first = timings.first,
                      !first.token.contains(where: { $0.isLetter || $0.isNumber }) {
                    timings.removeFirst()
                }
                text = Self.text(of: timings)
            }
            if !text.contains(where: \.isLetter), let plain {
                text = plain.text
                timings = plain.timings
            } else if !text.contains(where: \.isLetter) {
                var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
                let result = try await asr.transcribe(samples, decoderState: &state, language: hint)
                text = result.text
                timings = result.tokenTimings ?? []
            }
            guard let booster, !timings.isEmpty else { return text }
            guard let rescored = await booster.rescore(text: text, tokenTimings: timings, audioSamples: samples)
            else { return text }
            guard let screen, rescored.wasModified else { return rescored.text }
            // Off the main thread: it waits for the spell checker (#284, D-150).
            let replacements = rescored.replacements.filter(\.shouldReplace)
                .map { ($0.originalWord, $0.replacementWord ?? $0.originalWord) }
            let written = rescored.text
            return await Task.detached(priority: .userInitiated) {
                ScreenVocabulary.keepingKnownWords(in: written, replacements: replacements, screenWords: screen.words,
                                                   dictionary: screen.dictionaryTerms, isKnownWord: screen.isKnownWord)
            }.value
        }
    }

    private static let sampleRate = 16_000.0
    /// When the spoken part of each context sentence ends, by the start of its last token.
    private var contextSentenceEnds: [String: Double] = [:]

    private func contextSentenceEnd(_ language: String, lead: [Float], asr: AsrManager, hint: Language?) async throws -> Double {
        if let known = contextSentenceEnds[language] { return known }
        var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        let result = try await asr.transcribe(lead, decoderState: &state, language: hint)
        let end = result.tokenTimings?.last?.startTime ?? Double(lead.count) / Self.sampleRate
        contextSentenceEnds[language] = end
        return end
    }
    /// Clips shorter than this get context.
    static let contextMaximumSeconds = 3.0

    /// The text of SentencePiece tokens, the way FluidAudio joins them.
    private static func text(of timings: [TokenTiming]) -> String {
        timings.map(\.token).joined()
            .replacingOccurrences(of: "\u{2581}", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Any language of the alphabet filters the same tokens; French would add an English word filter.
    private static func languageHint(for script: SpeechScript) -> Language {
        switch script {
        case .latin: return .german
        case .cyrillic: return .russian
        case .greek: return .greek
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
