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
final class FileAudioSource: @unchecked Sendable {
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

    static func open(_ url: URL, pieceSeconds: Double = FileTranscription.pieceSeconds) async throws -> FileAudioSource {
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
        guard FileTranscription.fits(seconds: duration.seconds) else { throw FileAudioError.tooLong }
        guard let reader = try? AVAssetReader(asset: asset) else { throw FileAudioError.unreadable }
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw FileAudioError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw FileAudioError.unreadable }
        return FileAudioSource(duration: duration.seconds, reader: reader, output: output,
                               cutter: PieceCutter(pieceSeconds: pieceSeconds))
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
    private var task: Task<Void, Never>?

    init(url: URL, engine: TranscriptionEngine, pieceSeconds: Double = FileTranscription.pieceSeconds,
         cleanup: @escaping () -> Cleanup) {
        self.url = url
        self.engine = engine
        self.pieceSeconds = pieceSeconds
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
        phase = .queued
        let task = Task { [weak self] in
            await previous?.value
            await self?.run()
        }
        self.task = task
        return task
    }

    /// Stops at once; a piece already with the model finishes in the background and is dropped.
    func cancel() {
        task?.cancel()
        if !isFinished { phase = .canceled }
    }

    private func run() async {
        guard !Task.isCancelled else { return }
        phase = .reading
        let started = Date()
        var source: FileAudioSource?
        defer { source?.close() }
        do {
            let opened = try await FileAudioSource.open(url, pieceSeconds: pieceSeconds)
            source = opened
            try Task.checkCancellation()
            if !engine.isReady {
                phase = .waitingForModel
                for await state in engine.$state.values {
                    if state == .ready { break }
                    if case .failed = state { throw ModelUnavailable() }
                }
            }
            try Task.checkCancellation()
            let setup = cleanup()
            let boost = !setup.dictionary.boostTerms.isEmpty
            let script = SpeechLanguages.commonScript(of: setup.languages)
            var raws: [String] = []
            var seconds = 0.0
            phase = .transcribing(0)
            while let piece = try await Self.next(opened) {
                try Task.checkCancellation()
                raws.append(try await engine.transcribe(piece, boost: boost, script: script))
                try Task.checkCancellation()
                seconds += Double(piece.count) / 16_000
                phase = .transcribing(FileTranscription.progress(done: seconds, of: opened.duration))
            }
            let raw = FileTranscription.join(raws)
            let text = await Task.detached { Self.clean(raw, setup) }.value
            try Task.checkCancellation()
            // Counts and seconds only, never the file's name or its words.
            Log.app.info("File transcribed: \(Int(seconds), privacy: .public) s of audio in \(raws.count, privacy: .public) pieces, \(Int(Date().timeIntervalSince(started)), privacy: .public) s")
            phase = text.isEmpty
                ? .failed(String(localized: "No speech was found in this file."), canRetry: false) : .done(text)
        } catch is CancellationError {
            phase = .canceled
        } catch let error as FileAudioError {
            guard !Task.isCancelled else { return }
            phase = .failed(error.localizedDescription, canRetry: false)
        } catch is ModelUnavailable {
            guard !Task.isCancelled else { return }
            phase = .failed(String(localized: "The speech model can't be used right now. Check Settings → Languages, then try again."),
                            canRetry: true)
        } catch {
            guard !Task.isCancelled else { return }
            Log.app.error("File transcription failed: \(error.localizedDescription, privacy: .public)")
            phase = .failed(String(localized: "Transcribing this file failed."), canRetry: true)
        }
    }

    private struct ModelUnavailable: Error {}

    private nonisolated static func next(_ source: FileAudioSource) async throws -> [Float]? {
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
