import AVFoundation
import MurmeliKit

/// Why a file can't be transcribed, said in the window (#117, D-78).
enum FileAudioError: LocalizedError {
    case noAudio, unreadable, tooLong

    var errorDescription: String? {
        switch self {
        case .noAudio: String(localized: "This file has no sound to transcribe.")
        case .unreadable: String(localized: "Murmeli can't read this file. It may be damaged or in a format macOS doesn't know.")
        case .tooLong: String(localized: "This file is longer than four hours. Murmeli transcribes files up to four hours long.")
        }
    }
}

/// A file's sound as 16 kHz mono samples, piece by piece (#117, D-78). The file is only read, never changed, and no
/// copy of its audio is written anywhere; at most one piece is held in memory.
final class AudioFileReader: @unchecked Sendable {
    let duration: Double
    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput
    private var cutter: PieceCutter
    private var pending: [[Float]] = []
    private var ended = false

    private init(duration: Double, reader: AVAssetReader, output: AVAssetReaderAudioMixOutput, cutter: PieceCutter) {
        self.duration = duration
        self.reader = reader
        self.output = output
        self.cutter = cutter
    }

    static func open(_ url: URL, pieceSeconds: Double = FileTranscription.pieceSeconds,
                     searchSeconds: Double = FileTranscription.searchSeconds, earliestSeconds: Double? = nil) async throws -> AudioFileReader {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        let duration: CMTime
        do {
            guard try await asset.load(.isReadable) else { throw FileAudioError.unreadable }
            tracks = try await asset.loadTracks(withMediaType: .audio)
            duration = try await asset.load(.duration)
        } catch let error as FileAudioError {
            throw error
        } catch {
            throw FileAudioError.unreadable
        }
        guard !tracks.isEmpty else { throw FileAudioError.noAudio }
        // A file that doesn't say how long it is (a stream) shows no percentage instead of being refused.
        let seconds = duration.seconds.isFinite ? duration.seconds : 0
        guard FileTranscription.fits(seconds: seconds) else { throw FileAudioError.tooLong }
        guard let reader = try? AVAssetReader(asset: asset) else { throw FileAudioError.unreadable }
        // The first audio track only: a second language or a commentary track is not mixed in.
        let output = AVAssetReaderAudioMixOutput(audioTracks: [tracks[0]], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw FileAudioError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw FileAudioError.unreadable }
        return AudioFileReader(duration: seconds, reader: reader, output: output,
                               cutter: PieceCutter(pieceSeconds: pieceSeconds, searchSeconds: searchSeconds,
                                                   earliestSeconds: earliestSeconds))
    }

    /// The next piece, or nil at the end of the file. Blocks while it reads: call it off the main thread.
    func nextPiece() throws -> [Float]? {
        while pending.isEmpty && !ended {
            if let buffer = output.copyNextSampleBuffer() {
                pending += cutter.add(Self.samples(of: buffer))
            } else {
                if reader.status == .failed { throw FileAudioError.unreadable }
                ended = true
                if let rest = cutter.finish() { pending.append(rest) }
            }
        }
        return pending.isEmpty ? nil : pending.removeFirst()
    }

    func close() {
        if reader.status == .reading { reader.cancelReading() }
    }

    private static func samples(of buffer: CMSampleBuffer) -> [Float] {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { return [] }
        let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
        var samples = [Float](repeating: 0, count: count)
        samples.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: raw.count, destination: base)
        }
        return samples
    }
}

/// Transcribes one audio or video file in pieces, cleaned up like a dictation (#117, D-78). The transcript stays in
/// its window until you copy or save it: never in the history or the statistics, never logged.
@MainActor
final class FileTranscriber: ObservableObject {
    enum Phase: Equatable {
        case queued
        case reading
        case waitingForModel
        case transcribing(Double)
        case done(String)
        case failed(String, canRetry: Bool)
        case canceled
    }

    /// What a dictation's clean-up uses, read when the file starts.
    struct Cleanup: Sendable {
        var dictionary: UserDictionary
        var languages: [String]
        var removeDisfluencies: Bool
        var usage: LanguageUsage
    }

    let url: URL
    @Published private(set) var phase: Phase = .queued
    private let engine: TranscriptionEngine
    private let cleanup: () -> Cleanup
    private let pieceSeconds: Double
    /// The meeting's cutter, for `transcribe-file` in the meeting test only (#275, D-139); the app uses the defaults.
    private let searchSeconds: Double
    private let earliestSeconds: Double?
    private var task: Task<Void, Never>?
    /// The run that may still change `phase`: a canceled run's last piece finishes in the background and is dropped.
    private var generation = 0

    init(url: URL, engine: TranscriptionEngine, pieceSeconds: Double = FileTranscription.pieceSeconds,
         searchSeconds: Double = FileTranscription.searchSeconds, earliestSeconds: Double? = nil,
         cleanup: @escaping () -> Cleanup) {
        self.url = url
        self.engine = engine
        self.pieceSeconds = pieceSeconds
        self.searchSeconds = searchSeconds
        self.earliestSeconds = earliestSeconds
        self.cleanup = cleanup
    }

    var isFinished: Bool {
        switch phase {
        case .done, .failed, .canceled: true
        default: false
        }
    }

    /// Starts once `previous` has ended, so several files go one after another (AC13).
    @discardableResult
    func start(after previous: Task<Void, Never>? = nil) -> Task<Void, Never> {
        generation += 1
        let current = generation
        phase = .queued
        // A run canceled before waits for its last piece too, so two runs of one file never overlap.
        let earlier = task
        let task = Task { [weak self] in
            await previous?.value
            await earlier?.value
            await self?.run(current)
        }
        self.task = task
        return task
    }

    /// Stops at once; a piece already with the model finishes in the background and is dropped.
    func cancel() {
        task?.cancel()
        generation += 1
        if !isFinished { phase = .canceled }
    }

    /// Sets the phase only for the run that is current.
    private func set(_ phase: Phase, _ run: Int) {
        if run == generation { self.phase = phase }
    }

    /// Waits until the speech model is ready; a model that failed ends the file with Try again.
    private func waitForModel(_ run: Int) async throws {
        guard !engine.isReady else { return }
        set(.waitingForModel, run)
        for await state in engine.$state.values {
            if state == .ready { break }
            if case .failed = state { throw ModelUnavailable() }
        }
        try Task.checkCancellation()
    }

    private func run(_ run: Int) async {
        guard !Task.isCancelled, run == generation else { return }
        set(.reading, run)
        let started = Date()
        var source: AudioFileReader?
        defer { source?.close() }
        do {
            let opened = try await AudioFileReader.open(url, pieceSeconds: pieceSeconds, searchSeconds: searchSeconds,
                                                        earliestSeconds: earliestSeconds)
            source = opened
            try Task.checkCancellation()
            try await waitForModel(run)
            let setup = cleanup()
            let boost = !setup.dictionary.boostTerms.isEmpty
            let script = SpeechLanguages.commonScript(of: setup.languages)
            var raws: [String] = []
            var seconds = 0.0
            set(.transcribing(0), run)
            while let piece = try await Self.next(opened) {
                try Task.checkCancellation()
                // The model reloads when the languages change: the piece waits for it and goes again.
                while true {
                    do {
                        raws.append(try await engine.transcribe(FileTranscription.padded(piece), boost: boost, script: script))
                        break
                    } catch {
                        guard !engine.isReady, !Task.isCancelled else { throw error }
                        try await waitForModel(run)
                        set(.transcribing(FileTranscription.progress(done: seconds, of: opened.duration)), run)
                    }
                }
                try Task.checkCancellation()
                seconds += Double(piece.count) / 16_000
                set(.transcribing(FileTranscription.progress(done: seconds, of: opened.duration)), run)
            }
            let raw = FileTranscription.join(raws)
            let text = await Task.detached { Self.clean(raw, setup) }.value
            try Task.checkCancellation()
            // Counts and seconds only, never the file's name or its words.
            Log.app.info("File transcribed: \(Int(seconds), privacy: .public) s of audio in \(raws.count, privacy: .public) pieces, \(Int(Date().timeIntervalSince(started)), privacy: .public) s")
            set(text.isEmpty
                ? .failed(String(localized: "No speech was found in this file."), canRetry: false) : .done(text), run)
        } catch is CancellationError {
            set(.canceled, run)
        } catch let error as FileAudioError {
            set(.failed(error.localizedDescription, canRetry: false), run)
        } catch is ModelUnavailable {
            set(.failed(String(localized: "The speech model can't be used right now. Check Settings → Languages, then try again."),
                        canRetry: true), run)
        } catch {
            Log.app.error("File transcription failed: \(error.localizedDescription, privacy: .public)")
            set(.failed(String(localized: "Transcribing this file failed."), canRetry: true), run)
        }
    }

    private struct ModelUnavailable: Error {}

    private nonisolated static func next(_ source: AudioFileReader) async throws -> [Float]? {
        try await Task.detached { try source.nextPiece() }.value
    }

    /// The same clean-up as a dictation: the dictionary, fillers as set, Swiss spelling for Swiss German (AC9).
    nonisolated static func clean(_ raw: String, _ setup: Cleanup) -> String {
        let guess = LanguageGuess.detect(raw, among: setup.languages, usage: setup.usage)
        let swiss = guess.language == "de" && setup.languages.contains(SpeechLanguages.swissGerman)
        return TextPostProcessor.process(raw, dictionary: setup.dictionary, removeDisfluencies: setup.removeDisfluencies,
                                         swissSpelling: swiss)
    }
}
