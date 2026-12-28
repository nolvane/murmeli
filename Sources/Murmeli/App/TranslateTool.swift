#if MURMELI_TOOLS
import Foundation
import MurmeliKit
import Translation

/// `Murmeli translate --input <file.jsonl>` (#65, D-52)
///
/// Runs the translation step of rewriting by app the way a dictation does: Apple's Translation framework, the
/// time limit and the check. Each input line is `{"id": …, "text": …, "language": "de", "target": "en"}`, with
/// an optional `"swiss": true`; each output line adds `"outcome"` (`translated` or the reason it was not),
/// `"result"` (the text that would be pasted), `"translation"` (what the framework wrote, also when the check
/// sent it back) and `"ms"`. Pairs that aren't offered in the app yet are translated too, to measure them.
enum TranslateTool {
    struct Item: Codable {
        let id: String
        let text: String
        let language: String
        let target: String
        var swiss: Bool?
    }

    struct Line: Codable {
        let id: String
        let language: String
        let target: String
        let outcome: String
        let result: String
        let translation: String?
        let ms: Int
    }

    static func run(_ arguments: [String]) async -> Int32 {
        guard let index = arguments.firstIndex(of: "--input"), index + 1 < arguments.count else {
            printError("Usage: Murmeli translate --input <file.jsonl>")
            return 2
        }
        guard AppleTranslator.isAvailable else {
            printError("Translation needs macOS 26 or later.")
            return 1
        }
        let input = arguments[index + 1]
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
        var missing: Set<String> = Set(items.map { "\($0.language)>\($0.target)" })
        // macOS sometimes reports an installed pair as only supported while the Mac is short of memory (seen in Local
        // CI while a large model ran): ask up to three times, three seconds apart, before calling a pair missing.
        for attempt in 1...3 where !missing.isEmpty {
            if attempt > 1 { try? await Task.sleep(for: .seconds(3)) }
            for pair in missing {
                let parts = pair.split(separator: ">").map(String.init)
                // `isAvailable` above already refused macOS before 26.
                guard #available(macOS 26, *) else { continue }
                // A pair macOS doesn't offer stays missing too.
                if await AppleTranslator.status(from: parts[0], to: parts[1]) == .installed { missing.remove(pair) }
            }
        }
        if !missing.isEmpty {
            printError("These language pairs aren't installed on this Mac: \(missing.sorted().joined(separator: ", ")). "
                       + "Install them in System Settings → General → Language & Region → Translation Languages.")
            return 1
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        final class Written: @unchecked Sendable { var text: String? }
        for item in items {
            let started = Date()
            let written = Written()
            let outcome = await TranslateFlow.run(
                item.text, language: item.language, target: item.target, swissSpelling: item.swiss ?? false,
                offered: TranslateFlow.sources,
                isKnownWord: ScreenWords.knownWordCheck(spokenLanguages: [item.language])
            ) { text, source, target in
                let result = try await AppleTranslator.translate(text, from: source, to: target)
                written.text = result
                return result
            }
            let label: String
            switch outcome {
            case .rewritten: label = "translated"
            case .original(.check(let failure)): label = "check: \(failure)"
            case .original(let reason): label = "\(reason)"
            }
            let line = Line(id: item.id, language: item.language, target: item.target, outcome: label,
                            result: outcome.text(original: item.text), translation: written.text,
                            ms: Int(Date().timeIntervalSince(started) * 1000))
            if let json = try? encoder.encode(line), let string = String(data: json, encoding: .utf8) { print(string) }
        }
        return 0
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
#endif
