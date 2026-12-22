#if MURMELI_TOOLS
import Foundation
import MurmeliKit

/// `Murmeli transcribe-file <file>`: a file through the app's own file transcription (#117, D-78), piece by piece,
/// started before the model is ready so it also waits for it. Used by `scripts/test-transcription.sh`.
@MainActor
enum FileTool {
    static func run(_ arguments: [String]) async -> Int32 {
        guard arguments.count >= 2 else {
            printError("Usage: Murmeli transcribe-file <audio or video file> [--piece-seconds <n>] [--search-seconds <n>] [--earliest <n>] [--languages en,de-CH] [--dictionary <file>]")
            return 2
        }
        let url = URL(fileURLWithPath: arguments[1])
        let pieceSeconds = value(after: "--piece-seconds", in: arguments).flatMap(Double.init) ?? FileTranscription.pieceSeconds
        // A meeting's cutter on a file, for the meeting test (#275, D-139): `--search-seconds 6 --earliest 8`.
        let searchSeconds = value(after: "--search-seconds", in: arguments).flatMap(Double.init) ?? FileTranscription.searchSeconds
        let earliestSeconds = value(after: "--earliest", in: arguments).flatMap(Double.init)
        let languages = (value(after: "--languages", in: arguments) ?? "en")
            .split(separator: ",").map(String.init).filter { SpeechLanguages.all.contains($0) }
        let dictionary = value(after: "--dictionary", in: arguments)
            .flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }.map(UserDictionary.parse) ?? .empty

        let engine = TranscriptionEngine()
        let transcriber = FileTranscriber(url: url, engine: engine, pieceSeconds: pieceSeconds, searchSeconds: searchSeconds,
                                          earliestSeconds: earliestSeconds) {
            .init(dictionary: dictionary, languages: languages, removeDisfluencies: true, usage: LanguageUsage())
        }
        let started = Date()
        let task = transcriber.start()
        await engine.prepare()
        await task.value
        switch transcriber.phase {
        case let .done(text):
            printError(String(format: "transcribed in %.1f s", Date().timeIntervalSince(started)))
            print(text)
            return 0
        case let .failed(message, _):
            printError(message)
            return 1
        default:
            printError("Ended as \(transcriber.phase)")
            return 1
        }
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
#endif
