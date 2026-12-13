import Foundation

/// Translating a dictation for an app or website rule (#65, D-52): after rewriting, the text goes through
/// the Apple Translation framework on the Mac, then through the same check as a rewrite, across the two languages.
/// A failed check, an error (such as a language not installed) or the time limit pastes the text as it was.
/// The translator is passed in, so every path is tested without it.
public enum TranslateFlow {

    /// The languages a dictation may be in: those rewriting supports and the check has word lists for (D-30).
    public static let sources = ["de", "fr", "it", "en"]

    /// The languages offered as a target: only pairs measured with `scripts/test-translation.sh` (D-52), English
    /// first, so an unknown stored target reads as English. German, French and Italian since #201 (D-103).
    public static let targets = ["en", "de", "fr", "it"]

    /// Whether a dictation in `language` is translated into `target`: two different languages, the dictation's
    /// supported and the target offered.
    public static func translates(from language: String?, to target: String?, offered: [String] = targets) -> Bool {
        guard let language, let target else { return false }
        return language != target && sources.contains(language) && offered.contains(target)
    }

    /// 3 s plus 5 ms per word, at most 8 s. Measured: about 50 ms per dictation once a language pair is loaded,
    /// up to 0.7 s for the first one (D-52).
    public static func timeLimit(words: Int) -> Duration {
        .milliseconds(min(8_000, 3_000 + 5 * max(0, words)))
    }

    /// - Parameter translate: the text, the dictation's language and the target; throws when it can't.
    /// - Parameter offered: the targets offered; `Murmeli translate` measures pairs not offered yet.
    public static func run(_ text: String, language: String?, target: String?, swissSpelling: Bool,
                           timeLimit: Duration? = nil, offered: [String] = targets,
                           isKnownWord: (@Sendable (String) -> Bool)? = nil,
                           translate: @escaping @Sendable (String, String, String) async throws -> String)
        async -> RewriteFlow.Outcome {
        guard let language, let target, translates(from: language, to: target, offered: offered) else {
            return .original(.unsupportedLanguage)
        }
        let limit = timeLimit ?? Self.timeLimit(words: DictationStats.wordCount(of: text))
        let outcome = await RewriteFlow.run(text, language: language, prompt: text, style: nil,
                                            swissSpelling: swissSpelling && target == "de", timeLimit: limit,
                                            target: target, isKnownWord: isKnownWord) { text in
            try await translate(text, language, target)
        }
        if case .rewritten(let result) = outcome, addsTime(original: text, result: result, language: language, target: target) {
            return .original(.check(.timeChanged))
        }
        return outcome
    }

    /// A time of day the translation names that the text doesn't: "halb zehn" (half past nine) written "dix heures
    /// et demie" (measured twice in 84, D-52). Times read in words and digits as #78's check does. Only an added
    /// time counts: a time the reader misses in the result ("at eight" for "alle otto") is no reason to send it back.
    static func addsTime(original: String, result: String, language: String, target: String) -> Bool {
        let had = EditChecks.times(in: original, language: language)
        return EditChecks.times(in: result, language: target).contains { $0.value > (had[$0.key] ?? 0) }
    }
}
