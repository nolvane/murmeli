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

    init() {
        state = Self.isDownloaded ? .ready : .notDownloaded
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
        if !Self.isDownloaded { state = .downloading }
        let task = Task { @MainActor in
            let manager = OfflineDiarizerManager(config: .default)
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
    func separate(_ samples: [Float]) async throws -> [MeetingSpeakers.Turn] {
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
