#if canImport(llama)
import Foundation
import llama

/// Runs GGUF models through llama.cpp's C API. The whole file compiles only when the llama
/// framework is linked. Until then, GGUF models stay listed as unavailable.
///
/// Every C function used here is declared in llama.cpp's include/llama.h at the pinned commit.
actor LlamaEngine {
    struct ChatTurn {
        let role: String
        let content: String
    }

    struct Settings: Equatable {
        var contextLength: Int = 4096
        var batchSize: Int = 512
        var threads: Int = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
        var temperature: Float = 0.7
        var topP: Float = 0.9
        var maxNewTokens: Int = 1024
        /// Layers offloaded to the GPU through Metal. Large values offload all layers that fit.
        var gpuLayers: Int32 = 99
    }

    enum Failure: LocalizedError {
        case notLoaded
        case modelLoadFailed(String)
        case contextFailed
        case noChatTemplate
        case templateFailed
        case promptTooLong(tokens: Int, limit: Int)
        case decodeFailed(Int32)

        var errorDescription: String? {
            switch self {
            case .notLoaded:
                return "No GGUF model is loaded."
            case .modelLoadFailed(let path):
                return "llama.cpp could not load \(path). The file may be incomplete or unsupported."
            case .contextFailed:
                return "The model loaded, but its context could not be created. Try a shorter context length."
            case .noChatTemplate:
                return "This GGUF file has no chat template, so prompts cannot be formatted for it."
            case .templateFailed:
                return "The chat template could not be applied to this conversation."
            case .promptTooLong(let tokens, let limit):
                return "The conversation is \(tokens) tokens, more than the \(limit) token limit. Start a new chat or raise the context length."
            case .decodeFailed(let code):
                return "llama.cpp failed while processing the prompt (code \(code))."
            }
        }
    }

    private static let backendReady: Bool = {
        llama_backend_init()
        return true
    }()

    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var vocab: OpaquePointer?
    private(set) var loadedPath: String?

    var isLoaded: Bool { model != nil && context != nil }

    /// Loads a GGUF file. Any previously loaded model is released first.
    func load(path: String, settings: Settings) throws {
        unload()
        _ = Self.backendReady

        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = settings.gpuLayers
        guard let loaded = llama_model_load_from_file(path, modelParams) else {
            throw Failure.modelLoadFailed(path)
        }

        var contextParams = llama_context_default_params()
        contextParams.n_ctx = UInt32(settings.contextLength)
        contextParams.n_batch = UInt32(settings.batchSize)
        contextParams.n_threads = Int32(settings.threads)
        contextParams.n_threads_batch = Int32(settings.threads)

        guard let created = llama_init_from_model(loaded, contextParams) else {
            llama_model_free(loaded)
            throw Failure.contextFailed
        }
        model = loaded
        context = created
        vocab = llama_model_get_vocab(loaded)
        loadedPath = path
    }

    /// Frees the context and model. Safe to call when nothing is loaded.
    func unload() {
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        context = nil
        model = nil
        vocab = nil
        loadedPath = nil
    }

    /// Streams the reply to a conversation. Cancelling the stream stops generation at the next token.
    nonisolated func generate(_ turns: [ChatTurn], settings: Settings) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.run(turns: turns, settings: settings) { piece in
                        continuation.yield(piece)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(turns: [ChatTurn], settings: Settings, emit: @Sendable (String) -> Void) async throws {
        guard let model, let context, let vocab else { throw Failure.notLoaded }

        let prompt = try formatPrompt(turns, model: model)
        var tokens = try tokenize(prompt, vocab: vocab)
        let budget = settings.contextLength - settings.maxNewTokens
        guard tokens.count < budget else {
            throw Failure.promptTooLong(tokens: tokens.count, limit: budget)
        }

        // Each reply starts from an empty KV cache, so earlier replies do not leak into this one.
        llama_memory_clear(llama_get_memory(context), true)

        let sampler = makeSampler(settings)
        defer { llama_sampler_free(sampler) }

        try decode(&tokens, context: context)

        var pending: [UInt8] = []
        for _ in 0..<settings.maxNewTokens {
            try Task.checkCancellation()
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            llama_sampler_accept(sampler, token)

            pending += piece(for: token, vocab: vocab)
            if let text = Self.takeValidText(&pending) {
                emit(text)
            }

            var next = [token]
            try decode(&next, context: context)
        }
        if !pending.isEmpty {
            emit(String(decoding: pending, as: UTF8.self))
        }
    }

    private func formatPrompt(_ turns: [ChatTurn], model: OpaquePointer) throws -> String {
        guard let template = llama_model_chat_template(model, nil) else {
            throw Failure.noChatTemplate
        }

        var owned: [UnsafeMutablePointer<CChar>] = []
        defer { owned.forEach { free($0) } }
        var chat: [llama_chat_message] = []
        for turn in turns {
            let role = strdup(turn.role)!
            let content = strdup(turn.content)!
            owned.append(role)
            owned.append(content)
            chat.append(llama_chat_message(role: UnsafePointer(role), content: UnsafePointer(content)))
        }

        let needed = llama_chat_apply_template(template, chat, chat.count, true, nil, 0)
        guard needed > 0 else { throw Failure.templateFailed }
        var buffer = [CChar](repeating: 0, count: Int(needed) + 1)
        let written = llama_chat_apply_template(template, chat, chat.count, true, &buffer, Int32(buffer.count))
        guard written > 0 else { throw Failure.templateFailed }
        return String(cString: buffer)
    }

    private func tokenize(_ text: String, vocab: OpaquePointer) throws -> [llama_token] {
        let bytes = Array(text.utf8CString)
        let length = Int32(bytes.count - 1)
        // A negative return value is the number of tokens needed.
        let needed = -llama_tokenize(vocab, bytes, length, nil, 0, true, true)
        guard needed > 0 else { throw Failure.decodeFailed(needed) }
        var tokens = [llama_token](repeating: 0, count: Int(needed))
        let count = llama_tokenize(vocab, bytes, length, &tokens, Int32(tokens.count), true, true)
        guard count > 0 else { throw Failure.decodeFailed(count) }
        return Array(tokens.prefix(Int(count)))
    }

    private func decode(_ tokens: inout [llama_token], context: OpaquePointer) throws {
        let status: Int32 = tokens.withUnsafeMutableBufferPointer { buffer in
            let batch = llama_batch_get_one(buffer.baseAddress, Int32(buffer.count))
            return llama_decode(context, batch)
        }
        guard status == 0 else { throw Failure.decodeFailed(status) }
    }

    private func piece(for token: llama_token, vocab: OpaquePointer) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var written = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if written < 0 {
            buffer = [CChar](repeating: 0, count: Int(-written))
            written = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        }
        return buffer.prefix(Int(max(written, 0))).map { UInt8(bitPattern: $0) }
    }

    private func makeSampler(_ settings: Settings) -> OpaquePointer {
        let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())!
        llama_sampler_chain_add(chain, llama_sampler_init_top_p(settings.topP, 1))
        llama_sampler_chain_add(chain, llama_sampler_init_temp(settings.temperature))
        llama_sampler_chain_add(chain, llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max)))
        return chain
    }

    /// Returns the longest prefix of the pending bytes that is complete UTF-8, and keeps an unfinished
    /// multi-byte character for the next token.
    static func takeValidText(_ pending: inout [UInt8]) -> String? {
        guard !pending.isEmpty else { return nil }
        var end = pending.count
        for back in 1...min(4, pending.count) {
            let byte = pending[pending.count - back]
            if byte & 0xC0 != 0x80 {
                let needed = byte >= 0xF0 ? 4 : (byte >= 0xE0 ? 3 : (byte >= 0xC0 ? 2 : 1))
                if needed > back { end = pending.count - back }
                break
            }
        }
        guard end > 0 else { return nil }
        let text = String(decoding: pending[..<end], as: UTF8.self)
        pending.removeFirst(end)
        return text
    }
}
#endif
