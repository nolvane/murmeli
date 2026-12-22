#if MURMELI_TOOLS
import FluidAudio
import Foundation
import MurmeliKit

/// `Murmeli transcribe <audio file> [--dictionary <file>] [--screen-text <file>] [--other-screen-text <file>] [--screen-words <file>] [--languages de-CH,en] [--runs <n>] [--context <language>] [--sound-aliases <file>]`
///
/// Runs the same pipeline as the app on a file and prints the text and timings.
/// Used for testing and benchmarking without a microphone. `--screen-text` boosts the special words of a
/// text the way a dictation does with the focused window (#37), `--other-screen-text` adds the text of the other
/// windows on screen, ranked after it (#104); `--screen-words` boosts the words of a
/// file as they are, one per line, to measure what more words cost.
/// Two measurement flags for the mixed-language test (#114, D-58): `--context de` gives a short clip the context
/// sentence of that language (D-13), as the app does once it is your main language, which the CLI's empty usage
/// never makes it; `--sound-aliases` reads lines `Pfeil -> File` and gives the keyword model the left
/// side as a spoken alias of the right one, without the rule's text substitution. As in the app, a short clip is
/// first tried without the context sentence when English is among `--languages` (#114, D-88); `--context-only` skips
/// that, as the app worked before.
@MainActor
enum CommandLineTool {

    static func run(_ arguments: [String]) async -> Int32 {
        guard arguments.count >= 2, arguments[0] == "transcribe" else {
            printError("Usage: Murmeli transcribe <audio file> [--dictionary <file>] [--screen-text <file>] [--other-screen-text <file>] [--screen-words <file>] [--languages de-CH,en] [--runs <n>] [--context <language>] [--context-only] [--sound-aliases <file>]")
            return 2
        }
        let audioURL = URL(fileURLWithPath: arguments[1])
        let dictionaryPath = value(after: "--dictionary", in: arguments)
        let screenTextPath = value(after: "--screen-text", in: arguments)
        let screenWordsPath = value(after: "--screen-words", in: arguments)
        let otherScreenTextPath = value(after: "--other-screen-text", in: arguments)
        let soundAliasesPath = value(after: "--sound-aliases", in: arguments)
        let contextLanguage = value(after: "--context", in: arguments)
        let contextOnly = arguments.contains("--context-only")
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
        if dictionaryPath != nil || soundAliasesPath != nil {
            let text = dictionaryPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            dictionary = UserDictionary.parse(text)
            // Sound aliases reach the keyword model only; the pasted text never gets their substitution (D-58).
            let aliases = soundAliasesPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            engine.updateVocabulary(aliases.isEmpty ? dictionary : UserDictionary.parse(text + "\n" + aliases))
            while engine.vocabularyState == .loading {
                try? await Task.sleep(for: .milliseconds(50))
            }
            printError("vocabulary: \(engine.vocabularyState)")
        }

        var screenWords: [String] = []
        if screenTextPath != nil || otherScreenTextPath != nil {
            let text = screenTextPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            let others = otherScreenTextPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            let started = Date()
            let focused = ScreenWords.candidates(in: text, spokenLanguages: languages, dictionary: dictionary.boostTerms)
            screenWords = ScreenWords.candidates(focused: focused, others: others, spokenLanguages: languages,
                                                 dictionary: dictionary.boostTerms)
            // The words of a test file, never of a screen: the app logs counts only.
            printError(String(format: "screen text: %d words picked in %.0f ms: ", screenWords.count,
                              Date().timeIntervalSince(started) * 1000) + screenWords.joined(separator: ", "))
        } else if let screenWordsPath {
            screenWords = ((try? String(contentsOfFile: screenWordsPath, encoding: .utf8)) ?? "")
                .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        var screenBooster: TranscriptionEngine.ScreenBoost?
        if !screenWords.isEmpty {
            let isKnownWord = ScreenWords.knownWordCheck(spokenLanguages: languages)
            _ = await engine.screenBooster(words: ["Warmup"], dictionary: .empty, isKnownWord: isKnownWord)
            let started = Date()
            screenBooster = await engine.screenBooster(words: screenWords, dictionary: dictionary, isKnownWord: isKnownWord)
            printError(String(format: "screen booster: %d words in %.0f ms", screenWords.count,
                              Date().timeIntervalSince(started) * 1000))
        }

        let samples: [Float]
        do {
            samples = try AudioConverter().resampleAudioFile(audioURL)
        } catch {
            printError("Could not read audio: \(error.localizedDescription)")
            return 1
        }
        let seconds = Double(samples.count) / AudioRecorder.sampleRate

        let context = contextLanguage ?? SpeechContext.language(among: languages, usage: LanguageUsage())
        for run in 1...runs {
            let started = Date()
            do {
                let raw = try await engine.transcribe(
                    samples, boost: !dictionary.boostTerms.isEmpty || soundAliasesPath != nil || screenBooster != nil,
                    script: SpeechLanguages.commonScript(of: languages),
                    context: context,
                    plainFirst: !contextOnly && SpeechContext.plainFirst(among: languages, context: context),
                    screen: screenBooster)
                let elapsed = Date().timeIntervalSince(started)
                let language = LanguageGuess.detect(raw, among: languages, usage: LanguageUsage()).language
                let swiss = language == "de" && languages.contains(SpeechLanguages.swissGerman)
                let cleaned = TextPostProcessor.process(raw, dictionary: dictionary, swissSpelling: swiss)
                // A snippet as the app pastes it (#108, D-56).
                let text = Snippets.paste(for: cleaned, in: dictionary, swissSpelling: swiss) ?? cleaned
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
#endif
