import Foundation
import MurmeliKit

/// `Murmeli rewrite --input <file.jsonl> [--model <file.gguf>] [--download]`
///
/// Runs rewriting by app (#38) the way a dictation does, with the real model, the time limit and the check.
/// Each input line is `{"id": …, "text": …, "language": "de", "style": "formal", "swiss": true}`, with an
/// optional `"target": "en"` to translate (#65; `swiss` then applies to the result); each output
/// line adds `"outcome"` (`rewritten` or the reason it was not), `"result"` (the text that would be pasted)
/// and `"ms"`. `--download` fetches the model into Murmeli's folder first when it is missing.
@MainActor
enum RewriteTool {

    struct Item: Codable {
        let id: String
        let text: String
        let language: String?
        let style: RewriteStyle
        var target: String?
        var swiss: Bool?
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
            printError("Usage: Murmeli rewrite --input <file.jsonl> [--model <file.gguf>] [--download]")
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

        let rewriter = LlamaRewriter(modelURL: modelURL)
        defer { rewriter.unload(wait: true) }
        rewriter.prepare()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        final class Written: @unchecked Sendable { var text: String? }
        for item in items {
            let started = Date()
            let written = Written()
            let outcome = await RewriteFlow.run(
                item.text, language: item.language, style: item.style, target: item.target,
                swissSpelling: item.swiss ?? false,
                isKnownWord: ScreenWords.knownWordCheck(spokenLanguages: item.language.map { [$0] } ?? [])
            ) { prompt in
                let text = try await rewriter.rewrite(prompt)
                written.text = text
                return text
            }
            let name: String
            var model: String?
            switch outcome {
            case .rewritten: name = "rewritten"
            case .original(let reason):
                name = String(describing: reason)
                if case .check = reason { model = written.text }
            }
            let line = Line(id: item.id, outcome: name, result: outcome.text(original: item.text),
                            ms: Int(Date().timeIntervalSince(started) * 1000), model: model)
            if let json = try? encoder.encode(line), let string = String(data: json, encoding: .utf8) {
                print(string)
                fflush(stdout)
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
