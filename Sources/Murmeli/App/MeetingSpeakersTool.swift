#if MURMELI_TOOLS
import FluidAudio
import Foundation
import MurmeliKit

/// `Murmeli meeting-speakers <audio file> [--languages en]`: runs what a meeting does at Stop with speaker separation
/// on (#112, part 3, D-83) on a file standing in for the others' sound: the speaker model's turns, each transcribed,
/// printed as the meeting's Markdown with timings. Downloads the speaker model on the first run. For checking the
/// real model on synthetic meetings (`scripts/meeting-test/`); nothing is written.
enum MeetingSpeakersTool {
    @MainActor
    static func run(_ arguments: [String]) async -> Int32 {
        guard arguments.count >= 2 else {
            printError("Usage: Murmeli meeting-speakers <audio file> [--languages en]")
            return 2
        }
        let url = URL(fileURLWithPath: arguments[1])
        let languages = (arguments.firstIndex(of: "--languages").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "")
            .split(separator: ",").map(String.init).filter { SpeechLanguages.all.contains($0) }

        let engine = TranscriptionEngine()
        await engine.prepare()
        guard engine.isReady else {
            printError("Model failed to load: \(engine.state)")
            return 1
        }
        let audio: [Float]
        do {
            audio = try AudioConverter().resampleAudioFile(url)
        } catch {
            printError("Could not read audio: \(error.localizedDescription)")
            return 1
        }
        let separator = SpeakerSeparator()
        do {
            let prepared = Date()
            try await separator.prepare()
            printError(String(format: "speaker model ready in %.1f s", Date().timeIntervalSince(prepared)))
            let started = Date()
            let turns = try await separator.separate(audio)
            let separated = Date().timeIntervalSince(started)
            let script = SpeechLanguages.commonScript(of: languages)
            let pieces = try await MeetingSession.transcribeTurns(turns, of: audio) { samples in
                let raw = try await engine.transcribe(samples, boost: false, script: script)
                return TextPostProcessor.process(raw, dictionary: .empty, swissSpelling: false)
            }
            let total = Date().timeIntervalSince(started)
            var transcript = MeetingTranscript(started: Date(), appName: nil)
            transcript.replaceOthers(with: pieces)
            print(transcript.markdown(names: [.me: "Me", .others: "Others"], heading: url.lastPathComponent))
            printError(String(format: "%.1f min of sound: %d speakers, %d turns, separated in %.1f s, all in %.1f s",
                              Double(audio.count) / 16_000 / 60, Set(turns.map(\.speaker)).count, turns.count,
                              separated, total))
            return 0
        } catch {
            printError("Speaker separation failed: \(error.localizedDescription)")
            return 1
        }
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
#endif
