import Foundation

/// One rewrite from the cleaned transcript to the text that is pasted (#38, D-30): the prompt, a time
/// limit, Swiss spelling again and the check, with the dictation as it was whenever anything goes wrong.
/// The model is passed in, so every path is tested without one.
public enum RewriteFlow {

    public enum Outcome: Equatable, Sendable {
        case rewritten(String)
        case original(Reason)

        /// The text to paste.
        public func text(original: String) -> String {
            if case .rewritten(let text) = self { return text }
            return original
        }
    }

    public enum Reason: Equatable, Sendable {
        /// No worked examples for this language (or none detected).
        case unsupportedLanguage
        case failed
        case timedOut
        /// The text and the reply it may need don't fit the model's context (#101).
        case contextFull
        case check(RewriteCheck.Failure)
    }

    /// Thrown by the model when the prompt and the reply it may need don't fit its context (#101).
    public struct ContextFull: Error {
        public init() {}
    }

    /// The whole rewrite may take 4 s plus 25 ms per word of the dictation, at most 12 s. The model test
    /// measured at most 2.05 s on a recent Mac without the prompt cache; an M1 Pro is slower (D-30).
    public static func timeLimit(words: Int) -> Duration {
        .milliseconds(min(12_000, 4_000 + 25 * max(0, words)))
    }

    /// Tokens the model may write: twice the dictation and some room. A rewrite is never much longer.
    public static func tokenLimit(dictationTokens: Int) -> Int {
        2 * max(0, dictationTokens) + 32
    }

    /// - Parameter model: writes a reply to a prompt in Qwen's ChatML; it should stop soon after its task
    ///   is cancelled, though the result does not wait for it.
    public static func run(_ text: String, language: String?, style: RewriteStyle, swissSpelling: Bool,
                           timeLimit: Duration? = nil, isKnownWord: (@Sendable (String) -> Bool)? = nil,
                           model: @escaping @Sendable (String) async throws -> String) async -> Outcome {
        let prompt = language.flatMap { RewritePrompt.chatML(for: text, language: $0, style: style) }
        return await run(text, language: language, prompt: prompt, style: style, swissSpelling: swissSpelling,
                         timeLimit: timeLimit, isKnownWord: isKnownWord, model: model)
    }

    /// The same flow in a candidate style of the model test (#100): same limit, spelling and check, the check
    /// without a style's own rules.
    public static func run(_ text: String, language: String?, candidate: RewritePrompt.Candidate, swissSpelling: Bool,
                           timeLimit: Duration? = nil, isKnownWord: (@Sendable (String) -> Bool)? = nil,
                           model: @escaping @Sendable (String) async throws -> String) async -> Outcome {
        let prompt = language.flatMap { RewritePrompt.chatML(for: text, language: $0, candidate: candidate) }
        return await run(text, language: language, prompt: prompt, style: nil, swissSpelling: swissSpelling,
                         timeLimit: timeLimit, spokenNumbers: candidate.numbersInWords ?? false,
                         isKnownWord: isKnownWord, model: model)
    }

    /// A spoken instruction carried out on a selected text, for the model test of #101 (D-45; never in the app, D-30):
    /// `EditPrompt`, the same limits and fallback, the check with the instruction's numbers and the language it
    /// names. `swissSpelling` applies only when the result is German.
    /// - Parameter keepLanguage: The result must stay in the text's language even when the instruction names
    ///   another one, so a translation is sent back: a standing instruction (#115's model test, D-60).
    public static func edit(_ text: String, language: String?, instruction: String, swissSpelling: Bool,
                            timeLimit: Duration? = nil, isKnownWord: (@Sendable (String) -> Bool)? = nil,
                            keepLanguage: Bool = false,
                            model: @escaping @Sendable (String) async throws -> String) async -> Outcome {
        let prompt = language.flatMap { EditPrompt.chatML(for: text, instruction: instruction, language: $0) }
        let target = keepLanguage ? language : EditInstruction.target(of: instruction) ?? language
        return await run(text, language: language, prompt: prompt, style: nil,
                         swissSpelling: swissSpelling && target == "de", timeLimit: timeLimit, target: target,
                         instruction: instruction, isKnownWord: isKnownWord, model: model)
    }

    /// A reply to a received message, written from a dictated instruction, for the model test of #119 (D-65; never in
    /// the app, D-30): `ReplyPrompt`, the time limit by the words of both, the check with the message's numbers, and
    /// the dictation as it was whenever anything goes wrong.
    public static func reply(_ instruction: String, message: String, language: String?, style: RewriteStyle,
                             swissSpelling: Bool, timeLimit: Duration? = nil,
                             isKnownWord: (@Sendable (String) -> Bool)? = nil,
                             model: @escaping @Sendable (String) async throws -> String) async -> Outcome {
        let prompt = language.flatMap { ReplyPrompt.chatML(for: instruction, message: message, language: $0, style: style) }
        let limit = timeLimit ?? Self.timeLimit(words: DictationStats.wordCount(of: instruction)
                                                + DictationStats.wordCount(of: message))
        return await run(instruction, language: language, prompt: prompt, style: style, swissSpelling: swissSpelling,
                         timeLimit: limit, context: message, isKnownWord: isKnownWord, model: model)
    }

    static func run(_ text: String, language: String?, prompt: String?, style: RewriteStyle?, swissSpelling: Bool,
                    timeLimit: Duration?, target: String? = nil, instruction: String? = nil, spokenNumbers: Bool = false,
                    context: String? = nil, isKnownWord: (@Sendable (String) -> Bool)?,
                    model: @escaping @Sendable (String) async throws -> String) async -> Outcome {
        guard let language, let prompt else { return .original(.unsupportedLanguage) }
        let limit = timeLimit ?? Self.timeLimit(words: DictationStats.wordCount(of: text))
        guard let reply = await firstOf(limit: limit, { try await model(prompt) }) else {
            return .original(.timedOut)
        }
        let result: String
        switch reply {
        case .success(let text): result = text
        case .failure(let error): return .original(error is ContextFull ? .contextFull : .failed)
        }
        var cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if swissSpelling { cleaned = SwissSpelling.apply(cleaned) }
        if let failure = RewriteCheck.failure(original: text, rewritten: cleaned, language: language, style: style,
                                                target: target, instruction: instruction,
                                                spokenNumbers: spokenNumbers, context: context,
                                                isKnownWord: isKnownWord) {
            return .original(.check(failure))
        }
        return .rewritten(cleaned)
    }

    /// The work's result, or `nil` when the limit came first or the caller was cancelled. Returns then without
    /// waiting for the work, which is cancelled.
    static func firstOf(limit: Duration, _ work: @escaping @Sendable () async throws -> String) async
        -> Result<String, Error>? {
        let gate = Gate()
        let task = Task { () -> Result<String, Error> in
            do { return .success(try await work()) } catch { return .failure(error) }
        }
        Task { gate.resolve(await task.value) }
        Task {
            try? await Task.sleep(for: limit)
            if gate.resolve(nil) { task.cancel() }
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { gate.attach($0) }
        } onCancel: {
            // Settled first: cancelled work may return at once ("late" after a cancelled sleep), and that result
            // must never win over the cancellation.
            gate.resolve(nil)
            task.cancel()
        }
    }

    /// Hands over the first value only, whether it comes before or after the continuation.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Result<String, Error>??
        private var continuation: CheckedContinuation<Result<String, Error>?, Never>?

        func attach(_ continuation: CheckedContinuation<Result<String, Error>?, Never>) {
            lock.lock()
            if let value {
                lock.unlock()
                continuation.resume(returning: value)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }

        /// `true` for the first value.
        @discardableResult
        func resolve(_ result: Result<String, Error>?) -> Bool {
            lock.lock()
            guard value == nil else {
                lock.unlock()
                return false
            }
            value = .some(result)
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(returning: result)
            return true
        }
    }
}
