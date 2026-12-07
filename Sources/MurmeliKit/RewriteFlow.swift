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
        case check(RewriteCheck.Failure)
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
                         timeLimit: timeLimit, isKnownWord: isKnownWord, model: model)
    }

    static func run(_ text: String, language: String?, prompt: String?, style: RewriteStyle?, swissSpelling: Bool,
                    timeLimit: Duration?, isKnownWord: (@Sendable (String) -> Bool)?,
                    model: @escaping @Sendable (String) async throws -> String) async -> Outcome {
        guard let language, let prompt else { return .original(.unsupportedLanguage) }
        let limit = timeLimit ?? Self.timeLimit(words: DictationStats.wordCount(of: text))
        guard let reply = await firstOf(limit: limit, { try await model(prompt) }) else {
            return .original(.timedOut)
        }
        guard case .success(var result) = reply else { return .original(.failed) }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if swissSpelling { result = SwissSpelling.apply(result) }
        if let failure = RewriteCheck.failure(original: text, rewritten: result, language: language, style: style,
                                                isKnownWord: isKnownWord) {
            return .original(.check(failure))
        }
        return .rewritten(result)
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
            task.cancel()
            gate.resolve(nil)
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
