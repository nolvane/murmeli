import FluidAudio
import Foundation
import MurmeliKit

/// `Murmeli transcribe <audio file> [--dictionary <file>] [--languages de-CH,en] [--runs <n>]`
///
/// Runs the same pipeline as the app on a file and prints the text and timings.
/// Used for testing and benchmarking without a microphone.
@MainActor
enum CommandLineTool {

    static func run(_ arguments: [String]) async -> Int32 {
        guard arguments.count >= 2, arguments[0] == "transcribe" else {
            printError("Usage: Murmeli transcribe <audio file> [--dictionary <file>] [--languages de-CH,en] [--runs <n>]")
            return 2
        }
        let audioURL = URL(fileURLWithPath: arguments[1])
        let dictionaryPath = value(after: "--dictionary", in: arguments)
        let runs = max(1, Int(value(after: "--runs", in: arguments) ?? "1") ?? 1)
        let languages = (value(after: "--languages", in: arguments) ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { SpeechLanguages.all.contains($0) }

        let engine = TranscriptionEngine()
        let loadStart = Date()
        await engine.prepare()
        guard engine.isReady else {
            printError("Model failed to load: \(engine.state)")
            return 1
        }
        printError(String(format: "model ready in %.1f s", Date().timeIntervalSince(loadStart)))

        var dictionary = UserDictionary.empty
        if let dictionaryPath {
            let text = (try? String(contentsOfFile: dictionaryPath, encoding: .utf8)) ?? ""
            dictionary = UserDictionary.parse(text)
            engine.updateVocabulary(dictionary)
            while engine.vocabularyState == .loading {
                try? await Task.sleep(for: .milliseconds(50))
            }
            printError("vocabulary: \(engine.vocabularyState)")
        }

        let samples: [Float]
        do {
            samples = try AudioConverter().resampleAudioFile(audioURL)
        } catch {
            printError("Could not read audio: \(error.localizedDescription)")
            return 1
        }
        let seconds = Double(samples.count) / AudioRecorder.sampleRate

        for run in 1...runs {
            let started = Date()
            do {
                let raw = try await engine.transcribe(
                    samples, boost: !dictionary.isEmpty, script: SpeechLanguages.commonScript(of: languages),
                    context: SpeechContext.language(among: languages, usage: LanguageUsage()))
                let elapsed = Date().timeIntervalSince(started)
                let language = LanguageGuess.detect(raw, among: languages, usage: LanguageUsage()).language
                let swiss = language == "de" && languages.contains(SpeechLanguages.swissGerman)
                let text = TextPostProcessor.process(raw, dictionary: dictionary, swissSpelling: swiss)
                printError(String(format: "run %d: %.1f s audio in %.0f ms (%.0fx real time)",
                                  run, seconds, elapsed * 1000, seconds / elapsed))
                if run == runs {
                    if raw != text { printError("raw: \(raw)") }
                    print(text)
                }
            } catch {
                printError("Transcription failed: \(error.localizedDescription)")
                return 1
            }
        }
        return 0
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
