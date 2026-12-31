import FluidAudio
import Foundation
import MurmeliKit

/// Tells the others in a meeting apart (#112, part 3, D-83) with FluidAudio's offline pipeline (pyannote
/// community-1 segmentation and embeddings, VBx clustering; CC-BY-4.0, measured in D-81). The model, about 35 MB, is
/// downloaded into Murmeli's Models folder only after the user turns speaker separation on. Runs at Stop on the
/// others' sound, which is kept in memory for it and never written.
@MainActor
final class SpeakerSeparator: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading
        case ready
        case failed(String)
    }

    @Published private(set) var state: State

    private var manager: OfflineDiarizerManager?
    private var preparing: Task<Void, Error>?

    /// Stands in for the download on `demo check`, which never goes online (#311).
    private let standIn: (() async throws -> Void)?

    init(standIn: (() async throws -> Void)? = nil) {
        self.standIn = standIn
        state = standIn == nil && Self.isDownloaded ? .ready : .notDownloaded
    }

    /// For `render-previews` only: the switch's caption in a given state (#225).
    func showForPreview(state: State) { self.state = state }

    /// macOS 14 has a Core ML bug that can crash the offline pipeline (named in FluidAudio's own manager, fixed in
    /// macOS 15), and a crash would end the meeting: the switch is offered from macOS 15 on.
    nonisolated static var isSupported: Bool {
        if #available(macOS 15, *) { return true }
        return false
    }

    enum SeparatorError: LocalizedError {
        case notDownloaded
        var errorDescription: String? { "The speaker model is not downloaded." }
    }

    static var directory: URL { TranscriptionEngine.modelsDirectory }

    static var isDownloaded: Bool {
        let folder = directory.appendingPathComponent(Repo.diarizer.folderName, isDirectory: true)
        return ModelNames.OfflineDiarizer.requiredModels.allSatisfy {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    /// Downloads (only when missing) and loads the model. Called when the user turns speaker separation on, and
    /// before the first separation.
    func prepare() async throws {
        if manager != nil { return }
        if let preparing { return try await preparing.value }
        if standIn != nil || !Self.isDownloaded { state = .downloading }
        let task = Task { @MainActor in
            if let standIn { return try await standIn() }
            // Exclusive segments: where two speak at once, one of them gets the moment, so nothing is transcribed
            // twice (`MeetingSpeakers.turns` also clips what overlaps).
            var config = OfflineDiarizerConfig.default
            config.postProcessing.exclusiveSegments = true
            let manager = OfflineDiarizerManager(config: config)
            try await manager.prepareModels(directory: Self.directory)
            self.manager = manager
        }
        preparing = task
        do {
            try await task.value
            state = .ready
            Log.app.info("Speaker model ready")
        } catch {
            preparing = nil
            state = .failed(error.localizedDescription)
            Log.app.error("Speaker model failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    /// The turns of each speaker in 16 kHz mono sound, numbered by who spoke first.
    /// Never downloads at Stop: a model that isn't on disk by then fails the separation, and "Others" stays.
    func separate(_ samples: [Float]) async throws -> [MeetingSpeakers.Turn] {
        if manager == nil, preparing == nil, !Self.isDownloaded { throw SeparatorError.notDownloaded }
        try await prepare()
        guard let manager else { return [] }
        let result = try await manager.process(audio: samples)
        let turns = MeetingSpeakers.turns(result.segments.map {
            (id: $0.speakerId, start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
        })
        Log.app.info("Speakers told apart: \(Set(turns.map(\.speaker)).count, privacy: .public) in \(turns.count, privacy: .public) turns")
        return turns
    }
}
