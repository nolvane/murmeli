#if MURMELI_TOOLS
import Foundation
import MurmeliKit

/// `Murmeli rewrite --input <file.jsonl> [--model <file.gguf>] [--download] [--style-file <file.json>]`
///
/// Runs rewriting by app (#38) the way a dictation does, with the real model, the time limit and the check.
/// Each input line is `{"id": …, "text": …, "language": "de", "style": "formal", "swiss": true}`; each output
/// line adds `"outcome"` (`rewritten` or the reason it was not), `"result"` (the text that would be pasted)
/// and `"ms"`. `--download` fetches the model into Murmeli's folder first when it is missing.
/// A line with `"task": "title"` (and no style) asks for a voice note's title instead (#85, D-42): the outcome is
/// `titled` (the model's title passed the check), `timedOut` or `firstWords`, the result the title the note would get.
/// `--style-file` (#100) reads a candidate style of the model test (`style` text and `examples` per language);
/// lines without a `style` are rewritten in it, with the same prompt rules, limit and check. Never in Settings.
/// A line with an `"instruction"` (#101) carries out that spoken instruction on the text instead (`EditPrompt`);
/// `swiss` then means Swiss spelling for a German result; `"keepLanguage": true` sends back a result in another
/// language than the text, whatever the instruction asks (#115). A text too long for the model's context is `contextFull`.
@MainActor
enum RewriteTool {

    struct Item: Codable {
        let id: String
        let text: String
        let language: String?
        let style: RewriteStyle?
        var swiss: Bool?
        var task: String?
        /// A spoken edit instruction for the text (#101, model test only).
        var instruction: String?
        /// Keep the text's language whatever the instruction says, as a standing instruction would (#115, D-60).
        var keepLanguage: Bool?
        /// A received message the text replies to, as a dictated instruction, in `style` (#119, model test only).
        var context: String?
    }

    struct Line: Codable {
        let id: String
        let outcome: String
        let result: String
        let ms: Int
        /// What the model wrote, when the check sent it back: for reading the model test (#58). Test data only.
        let model: String?
    }

    static func run(_ arguments: [String]) async -> Int32 {
        guard let input = value(after: "--input", in: arguments) else {
            printError("Usage: Murmeli rewrite --input <file.jsonl> [--model <file.gguf>] [--download] [--style-file <file.json>]")
            return 2
        }
        let modelURL: URL
        if let path = value(after: "--model", in: arguments) {
            modelURL = URL(fileURLWithPath: path)
        } else {
            let model = RewriteModel()
            if !model.isReady, arguments.contains("--download") {
                printError("Downloading \(model.file.name)…")
                model.download()
                while case .downloading = model.state { try? await Task.sleep(for: .seconds(1)) }
                while model.state == .verifying { try? await Task.sleep(for: .seconds(1)) }
            }
            guard model.isReady else {
                printError("The rewriting model is missing: \(model.url.path) (add --download)")
                return 1
            }
            modelURL = model.url
        }

        guard let data = FileManager.default.contents(atPath: input), let text = String(data: data, encoding: .utf8) else {
            printError("Can't read \(input)")
            return 1
        }
        let items: [Item]
        do {
            items = try text.split(separator: "\n").map { try JSONDecoder().decode(Item.self, from: Data($0.utf8)) }
        } catch {
            printError("Bad input line: \(error)")
            return 1
        }

        var candidate: RewritePrompt.Candidate?
        if let path = value(after: "--style-file", in: arguments) {
            do {
                candidate = try JSONDecoder().decode(RewritePrompt.Candidate.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
            } catch {
                printError("Can't read the style file \(path): \(error)")
                return 1
            }
        }

        let rewriter = LlamaRewriter(modelURL: modelURL)
        defer { rewriter.unload(wait: true) }
        rewriter.prepare()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        final class Written: @unchecked Sendable { var text: String? }
        for item in items {
            let started = Date()
            let written = Written()
            if item.task == "title" {
                let outcome = await NoteTitle.run(item.text, language: item.language) { prompt in
                    let text = try await rewriter.rewrite(prompt, maxTokens: NoteTitle.maxTokens)
                    written.text = text
                    return text
                }
                var title = outcome.title
                if item.swiss == true { title = title.map(SwissSpelling.apply) }
                // A title that ran out of time says so, so the model test can run it once more (a busy Mac).
                let name = title != nil ? "titled" : outcome == .timedOut ? "timedOut" : "firstWords"
                emit(Line(id: item.id, outcome: name, result: title ?? VoiceNote.fallbackTitle(from: item.text),
                          ms: Int(Date().timeIntervalSince(started) * 1000),
                          model: outcome == .rejected ? written.text : nil),
                     encoder: encoder)
                continue
            }
            let isKnownWord = ScreenWords.knownWordCheck(spokenLanguages: item.language.map { [$0] } ?? [])
            let modelCall = { @Sendable (prompt: String) async throws -> String in
                let text = try await rewriter.rewrite(prompt)
                written.text = text
                return text
            }
            let outcome: RewriteFlow.Outcome
            if let context = item.context, let style = item.style {
                outcome = await RewriteFlow.reply(item.text, message: context, language: item.language, style: style,
                                                  swissSpelling: item.swiss ?? false, isKnownWord: isKnownWord,
                                                  model: modelCall)
            } else if let instruction = item.instruction {
                outcome = await RewriteFlow.edit(item.text, language: item.language, instruction: instruction,
                                                 swissSpelling: item.swiss ?? false, isKnownWord: isKnownWord,
                                                 keepLanguage: item.keepLanguage ?? false, model: modelCall)
            } else if let style = item.style {
                outcome = await RewriteFlow.run(item.text, language: item.language, style: style,
                                                swissSpelling: item.swiss ?? false, isKnownWord: isKnownWord, model: modelCall)
            } else if let candidate {
                outcome = await RewriteFlow.run(item.text, language: item.language, candidate: candidate,
                                                swissSpelling: item.swiss ?? false, isKnownWord: isKnownWord, model: modelCall)
            } else {
                printError("Line \(item.id) has neither a style, an instruction nor \"task\": \"title\" (or --style-file)")
                return 1
            }
            let name: String
            var model: String?
            switch outcome {
            case .rewritten: name = "rewritten"
            case .original(let reason):
                name = String(describing: reason)
                if case .check = reason { model = written.text }
            }
            emit(Line(id: item.id, outcome: name, result: outcome.text(original: item.text),
                      ms: Int(Date().timeIntervalSince(started) * 1000), model: model), encoder: encoder)
        }
        return 0
    }

    private static func emit(_ line: Line, encoder: JSONEncoder) {
        if let json = try? encoder.encode(line), let string = String(data: json, encoding: .utf8) {
            print(string)
            fflush(stdout)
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
