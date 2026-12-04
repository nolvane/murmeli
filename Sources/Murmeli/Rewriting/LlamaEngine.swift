import Foundation
import llama
import os

/// Set from any thread to stop a rewrite under way: checked after every token, and by llama.cpp between
/// the steps of processing a prompt.
final class StopFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)
    var isSet: Bool { state.withLock { $0 } }
    func set() { state.withLock { $0 = true } }
}

/// One language model loaded with llama.cpp (#38, D-30). Not thread-safe: `LlamaRewriter` uses it from one
/// queue only. Nothing it reads or writes is logged: llama.cpp's own log is switched off.
final class LlamaEngine {

    enum EngineError: Error {
        case loadFailed
        case contextFailed
        case tooLong
        case decodeFailed
    }

    /// Room for the fixed part of the prompt (about 700 tokens), a long dictation and its rewrite.
    static let contextSize: UInt32 = 8192

    private let model: OpaquePointer
    private let context: OpaquePointer
    private let vocab: OpaquePointer
    /// The fixed part of the last prompt (rules and examples) and the model's state right after it.
    /// Qwen3.5 mixes attention with recurrent layers, whose state can't be cut back to a shorter prefix,
    /// so the state after the fixed part is saved and restored instead (D-30).
    private var prefixTokens: [llama_token] = []
    private var prefixState: [UInt8] = []
    /// The stop flag of the rewrite under way, read by llama.cpp's abort callback.
    private var activeStop: StopFlag?
    private let batch: OpaquePointer
    /// The position of the next token in the context.
    private var position: Int32 = 0

    init(path: String) throws {
        Self.silenceLog()
        llama_backend_init()
        var modelParameters = llama_model_default_params()
        modelParameters.n_gpu_layers = 99
        guard let model = llama_model_load_from_file(path, modelParameters) else { throw EngineError.loadFailed }
        var contextParameters = llama_context_default_params()
        contextParameters.n_ctx = Self.contextSize
        contextParameters.n_batch = 2048
        contextParameters.no_perf = true
        guard let context = llama_init_from_model(model, contextParameters) else {
            llama_model_free(model)
            throw EngineError.contextFailed
        }
        guard let batch = llama_batch_ext_init(context) else {
            llama_free(context)
            llama_model_free(model)
            throw EngineError.contextFailed
        }
        self.model = model
        self.context = context
        self.batch = batch
        vocab = llama_model_get_vocab(model)
        llama_set_abort_callback(context, { data in
            guard let data else { return false }
            return Unmanaged<LlamaEngine>.fromOpaque(data).takeUnretainedValue().activeStop?.isSet ?? false
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        llama_batch_ext_free(batch)
        llama_free(context)
        llama_model_free(model)
    }

    /// The model's reply to `prefix + rest`, greedy as in the model test. `prefix` is the part that stays
    /// the same between dictations; when it is the same as last time, its saved state is used.
    /// - Parameter stop: set for cancellation and the time limit; the reply so far is dropped then.
    func generate(prefix: String, rest: String, maxTokens: (Int) -> Int, stop: StopFlag) throws -> String {
        activeStop = stop
        defer { activeStop = nil }
        let fixed = tokenize(prefix, addSpecial: true)
        let input = tokenize(rest, addSpecial: false)
        let maxTokens = maxTokens(input.count)
        guard fixed.count + input.count + maxTokens < Int(Self.contextSize) else { throw EngineError.tooLong }

        try ensurePrefix(fixed)
        if stop.isSet { throw CancellationError() }
        try decode(input)

        let sampler = llama_sampler_init_greedy()
        defer { llama_sampler_free(sampler) }
        var bytes: [UInt8] = []
        var piece = [CChar](repeating: 0, count: 256)
        for _ in 0..<maxTokens {
            if stop.isSet { throw CancellationError() }
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            let count = llama_token_to_piece(vocab, token, &piece, Int32(piece.count), 0, false)
            if count > 0 { bytes.append(contentsOf: piece.prefix(Int(count)).map { UInt8(bitPattern: $0) }) }
            try decode([token])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Prepares the model with the fixed part of a prompt while you speak, which also wakes the GPU (the first
    /// use after an update compiles its shaders, a few seconds).
    func warmUp(prefix: String, stop: StopFlag) throws {
        activeStop = stop
        defer { activeStop = nil }
        try ensurePrefix(tokenize(prefix, addSpecial: true))
    }

    /// Puts the model's state right after `fixed`: restored when it is the same as last time, else computed
    /// and saved.
    private func ensurePrefix(_ fixed: [llama_token]) throws {
        let memory = llama_get_memory(context)
        llama_memory_clear(memory, true)
        position = 0
        if fixed == prefixTokens, !prefixState.isEmpty,
           llama_state_seq_set_data(context, prefixState, prefixState.count, 0) == prefixState.count {
            // The fixed part is already in place.
            position = Int32(fixed.count)
        } else {
            llama_memory_clear(memory, true)
            prefixTokens = []
            prefixState = []
            try decode(fixed)
            let size = llama_state_seq_get_size(context, 0)
            var state = [UInt8](repeating: 0, count: size)
            if llama_state_seq_get_data(context, &state, size, 0) == size {
                prefixTokens = fixed
                prefixState = state
            }
        }
    }

    /// Feeds tokens to the model in batches; the logits of the last one are kept for sampling.
    private func decode(_ tokens: [llama_token]) throws {
        let batchSize = Int(llama_n_batch(context))
        var start = 0
        while start < tokens.count {
            let count = min(batchSize, tokens.count - start)
            llama_batch_ext_clear(batch)
            for offset in 0..<count {
                let index = llama_batch_ext_add_token(batch, 0, tokens[start + offset])
                guard index >= 0 else { throw EngineError.decodeFailed }
                var tokenPosition = position + Int32(offset)
                _ = llama_batch_ext_set_pos(batch, index, &tokenPosition)
                _ = llama_batch_ext_set_output_logits(batch, index, start + offset == tokens.count - 1)
            }
            let result = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            // 2: stopped by the abort callback.
            guard result == 0 else { throw result == 2 ? CancellationError() : EngineError.decodeFailed }
            position += Int32(count)
            start += count
        }
    }

    private func tokenize(_ text: String, addSpecial: Bool) -> [llama_token] {
        let length = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: Int(length) + 16)
        var count = llama_tokenize(vocab, text, length, &tokens, Int32(tokens.count), addSpecial, true)
        if count < 0 {
            tokens = [llama_token](repeating: 0, count: Int(-count))
            count = llama_tokenize(vocab, text, length, &tokens, Int32(tokens.count), addSpecial, true)
        }
        return Array(tokens.prefix(Int(max(0, count))))
    }

    /// llama.cpp logs to stderr by default; Murmeli keeps it quiet so no text of a dictation can end up there.
    private static func silenceLog() {
        llama_log_set({ _, _, _ in }, nil)
    }
}
