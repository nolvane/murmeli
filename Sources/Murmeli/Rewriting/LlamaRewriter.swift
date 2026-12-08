import Foundation
import MurmeliKit
import os

/// Rewrites with the language model, one at a time on its own queue (#38, D-30). The model loads on demand
/// (at the key press in an app with a rule), and is unloaded after ten minutes without a rewrite and before
/// the app quits, so its 3 GB are only taken while it is used.
final class LlamaRewriter: @unchecked Sendable {

    static let idleUnload: TimeInterval = 10 * 60

    let modelURL: URL
    private let queue = DispatchQueue(label: "ch.murmeli.rewriting", qos: .userInitiated)
    // Only touched on `queue`.
    private var engine: LlamaEngine?
    private var unloadTimer: DispatchWorkItem?
    /// The stop flag of the rewrite under way, so quitting can stop it.
    private let current = OSAllocatedUnfairLock<StopFlag?>(initialState: nil)

    init(modelURL: URL) {
        self.modelURL = modelURL
    }

    /// Loads the model in the background unless it is loaded, and processes the fixed part of the prompt
    /// most likely needed (the style of the app's rule, your most used language), so the rewrite after you
    /// speak only has the dictation left.
    func prepare(fixedPart: String? = nil) {
        let stop = StopFlag()
        queue.async { [self] in
            current.withLock { $0 = stop }
            defer {
                current.withLock { $0 = nil }
                scheduleUnload()
            }
            guard let engine = try? loadIfNeeded(), let fixedPart, !stop.isSet else { return }
            let started = Date()
            try? engine.warmUp(prefix: fixedPart, stop: stop)
            Log.engine.info("Rewriting prepared in \(Date().timeIntervalSince(started) * 1000, format: .fixed(precision: 0)) ms")
        }
    }

    /// The model's reply to a prompt from `RewritePrompt` (or `NoteTitle`, with its own token limit). Cancelling
    /// the task stops the model within a step.
    func rewrite(_ prompt: String, maxTokens: Int? = nil) async throws -> String {
        let stop = StopFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                queue.async { [self] in
                    current.withLock { $0 = stop }
                    defer {
                        current.withLock { $0 = nil }
                        scheduleUnload()
                    }
                    do {
                        if stop.isSet { throw CancellationError() }
                        let engine = try loadIfNeeded()
                        if stop.isSet { throw CancellationError() }
                        let parts = RewritePrompt.split(prompt)
                        let reply = try engine.generate(
                            prefix: parts.fixed, rest: parts.dictation,
                            maxTokens: { maxTokens ?? RewriteFlow.tokenLimit(dictationTokens: $0) }, stop: stop)
                        continuation.resume(returning: reply)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            stop.set()
        }
    }

    #if MURMELI_TEST_HOOKS
    /// Loads the model and waits for it, so a test session's first dictation finds it warm (#95). `false` when it
    /// could not be loaded.
    func loadForTest() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let loaded = (try? loadIfNeeded()) != nil
                scheduleUnload()
                continuation.resume(returning: loaded)
            }
        }
    }
    #endif

    /// Frees the model: when the feature is turned off or the model removed, in the background; when the
    /// app quits, waiting for it (llama.cpp stops the process at exit while a model is loaded), at most one
    /// step of a rewrite under way, which is stopped first. A file being removed stays readable until then.
    func unload(wait: Bool = false) {
        current.withLock { $0?.set() }
        let work = { [self] in
            unloadTimer?.cancel()
            unloadTimer = nil
            if engine != nil { Log.engine.info("Rewriting model unloaded") }
            engine = nil
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    private func loadIfNeeded() throws -> LlamaEngine {
        if let engine { return engine }
        let started = Date()
        let engine = try LlamaEngine(path: modelURL.path)
        Log.engine.info("Rewriting model loaded in \(Date().timeIntervalSince(started) * 1000, format: .fixed(precision: 0)) ms")
        self.engine = engine
        return engine
    }

    private func scheduleUnload() {
        unloadTimer?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.engine != nil else { return }
            self.engine = nil
            Log.engine.info("Rewriting model unloaded after \(Int(Self.idleUnload / 60)) idle minutes")
        }
        unloadTimer = item
        queue.asyncAfter(deadline: .now() + Self.idleUnload, execute: item)
    }
}
