import FluidAudio
import Foundation

/// The FLEURS speech clips in `Resources/Primers`, one per language, loaded when first needed and
/// kept in memory. See `TranscriptionEngine.transcribe` and THIRD_PARTY_NOTICES.md.
@MainActor
enum ContextClips {
    private static var cache: [String: [Float]] = [:]

    /// Read and resampled off the main thread the first time, so the overlay keeps moving (#56).
    static func samples(for language: String) async -> [Float]? {
        if let cached = cache[language] { return cached }
        let samples = await Task.detached { load(language) }.value
        if let samples { cache[language] = samples }
        return samples
    }

    private nonisolated static func load(_ language: String) -> [Float]? {
        guard let url = Bundle.main.url(forResource: language, withExtension: "wav", subdirectory: "Primers")
                ?? developmentURL(language),
              let samples = try? AudioConverter().resampleAudioFile(url), !samples.isEmpty
        else { return nil }
        return samples
    }

    /// `swift run` has no app bundle; use the files in the checkout. Debug builds only, so the path of
    /// the checkout never ends up in a release binary.
    private nonisolated static func developmentURL(_ language: String) -> URL? {
        #if DEBUG
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Primers/\(language).wav")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
        #else
        return nil
        #endif
    }
}
