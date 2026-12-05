import Foundation
import MLX
import MLXLLM
import MLXVLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers
import LlamaSwift

/// One resident local model at a time. MLX folders use mlx-swift-lm;
/// single-file GGUF models use llama.cpp with Metal acceleration on iPad.
actor InferenceEngine {
    enum Failure: LocalizedError {
        case noModelLoaded
        case loadFailed(String)
        case promptTooLong
        case tokenizationFailed
        case decodeFailed

        var errorDescription: String? {
            switch self {
            case .noModelLoaded:
                return "No model is loaded. Choose an installed model in Models."
            case .loadFailed(let reason):
                return "The model could not be loaded: \(reason)"
            case .promptTooLong:
                return "The prompt is too long for this GGUF runtime. Shorten the conversation and try again."
            case .tokenizationFailed:
                return "The GGUF tokenizer could not process this prompt."
            case .decodeFailed:
                return "llama.cpp could not decode the next token. Try a smaller context or model."
            }
        }
    }

    struct Options: Sendable {
        var maxTokens: Int
        var temperature: Double
    }

    private var container: ModelContainer?
    private var ggufModel: OpaquePointer?
    private var ggufContext: OpaquePointer?
    private var backendInitialized = false
    private(set) var loadedModelID: String?
    private var loadedFormat = "MLX"

    init() {
        // Keep MLX's buffer cache small so a 6 GB iPad has room for the app and the system.
        Memory.cacheLimit = 48 * 1024 * 1024
    }

    /// Loads weights from the app's model folder. GGUF models are loaded by llama.cpp.
    func load(modelID: String, directory: URL, vision: Bool, format: String = "MLX") async throws {
        if loadedModelID == modelID, (container != nil || ggufContext != nil) { return }
        unload()

        do {
            if format.uppercased() == "GGUF" {
                if !backendInitialized {
                    llama_backend_init()
                    backendInitialized = true
                }

                let fileManager = FileManager.default
                let files = fileManager.enumerator(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )?.compactMap { $0 as? URL } ?? []
                guard let file = files.first(where: { $0.pathExtension.lowercased() == "gguf" }) else {
                    throw Failure.loadFailed("No .gguf file was found in the installed model folder.")
                }

                var modelParameters = llama_model_default_params()
                modelParameters.n_gpu_layers = 99
                let model = file.path.withCString { path in
                    llama_model_load_from_file(path, modelParameters)
                }
                guard let model else {
                    throw Failure.loadFailed("llama.cpp could not open the GGUF file. Check that the file is complete and supported.")
                }

                var contextParameters = llama_context_default_params()
                contextParameters.n_ctx = 2048
                contextParameters.n_batch = 512
                contextParameters.n_threads = 4
                contextParameters.n_threads_batch = 4

                guard let context = llama_init_from_model(model, contextParameters) else {
                    llama_model_free(model)
                    throw Failure.loadFailed("The GGUF model opened, but its context could not be created. Try a smaller model.")
                }

                ggufModel = model
                ggufContext = context
                loadedFormat = "GGUF"
            } else {
                let tokenizer = #huggingFaceTokenizerLoader()
                if vision {
                    container = try await VLMModelFactory.shared.loadContainer(from: directory, using: tokenizer)
                } else {
                    container = try await LLMModelFactory.shared.loadContainer(from: directory, using: tokenizer)
                }
                loadedFormat = "MLX"
            }
            loadedModelID = modelID
        } catch {
            unload()
            throw Failure.loadFailed(error.localizedDescription)
        }
    }

    func unload() {
        if let context = ggufContext {
            llama_free(context)
            ggufContext = nil
        }
        if let model = ggufModel {
            llama_model_free(model)
            ggufModel = nil
        }
        container = nil
        loadedModelID = nil
        loadedFormat = "MLX"
        Memory.clearCache()
    }

    /// MLX token stream. The transcript remains the source of truth.
    func stream(_ messages: [Chat.Message], options: Options) throws -> AsyncThrowingStream<String, Error> {
        guard let container else { throw Failure.noModelLoaded }
        let parameters = GenerateParameters(
            maxTokens: options.maxTokens,
            temperature: Float(options.temperature),
            topP: 0.95
        )
        let session = ChatSession(container, generateParameters: parameters)
        return session.streamResponse(to: messages)
    }

    /// GGUF token stream. llama.cpp uses the tokenizer embedded in the model file.
    func streamGGUF(_ prompt: String, options: Options) throws -> AsyncThrowingStream<String, Error> {
        guard ggufModel != nil, ggufContext != nil else { throw Failure.noModelLoaded }

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try self.generateGGUF(prompt, options: options, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Runs on the engine actor so the llama.cpp context is never used concurrently.
    private func generateGGUF(
        _ prompt: String,
        options: Options,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) throws {
        guard let model = ggufModel, let context = ggufContext else { throw Failure.noModelLoaded }

        let vocabulary = llama_model_get_vocab(model)
        let byteCount = Int32(prompt.utf8.count)
        var tokens = [llama_token](repeating: 0, count: max(8, Int(byteCount) + 8))
        var tokenCount = llama_tokenize(
            vocabulary, prompt, byteCount, &tokens, Int32(tokens.count), true, true
        )
        if tokenCount < 0 {
            tokens = [llama_token](repeating: 0, count: Int(-tokenCount))
            tokenCount = llama_tokenize(
                vocabulary, prompt, byteCount, &tokens, Int32(tokens.count), true, true
            )
        }
        guard tokenCount > 0 else { throw Failure.tokenizationFailed }

        var promptTokens = Array(tokens.prefix(Int(tokenCount)))
        // Keep the prompt within the fixed 2K context and 512-token prefill batch.
        if promptTokens.count > 500 { promptTokens = Array(promptTokens.suffix(500)) }
        guard !promptTokens.isEmpty else { throw Failure.promptTooLong }

        var batch = llama_batch_init(512, 0, 1)
        defer { llama_batch_free(batch) }
        batch.n_tokens = Int32(promptTokens.count)

        for index in promptTokens.indices {
            batch.token[index] = promptTokens[index]
            batch.pos[index] = Int32(index)
            batch.n_seq_id[index] = 1
            if let sequenceIDs = batch.seq_id, let sequenceID = sequenceIDs[index] {
                sequenceID[0] = 0
            }
            batch.logits[index] = 0
        }
        batch.logits[Int(batch.n_tokens) - 1] = 1

        guard llama_decode(context, batch) == 0 else { throw Failure.decodeFailed }

        let vocabularySize = Int(llama_vocab_n_tokens(vocabulary))
        var currentPosition = batch.n_tokens
        var pendingBytes: [UInt8] = []
        let limit = max(1, min(options.maxTokens, 1024))

        for _ in 0..<limit {
            if Task.isCancelled { break }
            guard let logits = llama_get_logits_ith(context, batch.n_tokens - 1) else {
                throw Failure.decodeFailed
            }

            // Greedy sampling is deliberately used for predictable low-memory execution.
            var nextToken = llama_token(0)
            var bestLogit = logits[0]
            if vocabularySize > 1 {
                for index in 1..<vocabularySize where logits[index] > bestLogit {
                    bestLogit = logits[index]
                    nextToken = llama_token(index)
                }
            }
            if llama_vocab_is_eog(vocabulary, nextToken) { break }

            var piece = [CChar](repeating: 0, count: 128)
            var pieceLength = llama_token_to_piece(
                vocabulary, nextToken, &piece, Int32(piece.count), 0, false
            )
            if pieceLength < 0 {
                piece = [CChar](repeating: 0, count: Int(-pieceLength))
                pieceLength = llama_token_to_piece(
                    vocabulary, nextToken, &piece, Int32(piece.count), 0, false
                )
            }
            if pieceLength > 0 {
                pendingBytes.append(contentsOf: piece.prefix(Int(pieceLength)).map { UInt8(bitPattern: $0) })
                if let text = String(bytes: pendingBytes, encoding: .utf8) {
                    continuation.yield(text)
                    pendingBytes.removeAll(keepingCapacity: true)
                }
            }

            batch.n_tokens = 1
            batch.token[0] = nextToken
            batch.pos[0] = currentPosition
            batch.n_seq_id[0] = 1
            if let sequenceIDs = batch.seq_id, let sequenceID = sequenceIDs[0] {
                sequenceID[0] = 0
            }
            batch.logits[0] = 1
            currentPosition += 1

            guard llama_decode(context, batch) == 0 else { throw Failure.decodeFailed }
        }

        if !pendingBytes.isEmpty {
            continuation.yield(String(decoding: pendingBytes, as: UTF8.self))
        }
    }
}
