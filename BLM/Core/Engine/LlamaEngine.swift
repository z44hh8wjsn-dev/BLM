#if canImport(LlamaSwift)
import Foundation
import LlamaSwift

/// On-device GGUF inference through llama.cpp. Vision input is enabled when a matching
/// multimodal projector (mmproj GGUF) is installed beside the language-model GGUF.
/// Keep all llama.cpp / libmtmd imports and C interop inside this engine boundary.
actor LlamaEngine {
    struct ChatTurn: Sendable {
        let role: String
        let content: String
        var images: [URL] = []
    }

    struct Settings: Equatable, Sendable {
        var contextLength: Int = 4096
        var batchSize: Int = 128
        var threads: Int = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
        var temperature: Float = 0.7
        var topP: Float = 0.9
        var maxNewTokens: Int = 1024
        /// Layers offloaded to Metal. llama.cpp automatically uses the layers that fit.
        var gpuLayers: Int32 = 99
    }

    enum Failure: LocalizedError {
        case notLoaded
        case modelLoadFailed(String)
        case contextFailed
        case samplerFailed
        case noChatTemplate
        case templateFailed
        case promptTooLong(tokens: Int, limit: Int)
        case decodeFailed(Int32)
        case batchUnavailable
        case batchFailed(Int32)
        case projectorMissing
        case visionUnavailable
        case imageUnreadable(String)
        case multimodalTokenizationFailed(Int32)
        case multimodalEvaluationFailed(Int32)

        var errorDescription: String? {
            switch self {
            case .notLoaded:
                return "No GGUF model is loaded. Choose an installed model in Models."
            case .modelLoadFailed(let path):
                return "llama.cpp could not load \(URL(fileURLWithPath: path).lastPathComponent). The file may be incomplete or use an unsupported architecture."
            case .contextFailed:
                return "The model loaded, but its context could not be created. Try a smaller context length."
            case .samplerFailed:
                return "The GGUF generation sampler could not be initialized. Unload the model and try again."
            case .noChatTemplate:
                return "This GGUF file has no chat template, so BLM cannot format a conversation for it."
            case .templateFailed:
                return "The chat template could not be applied to this conversation."
            case .promptTooLong(let tokens, let limit):
                return "The conversation uses \(tokens) tokens, exceeding the \(limit)-token prompt budget. Start a new chat or lower the context setting."
            case .decodeFailed(let code):
                return "llama.cpp failed while processing the prompt (code \(code))."
            case .batchUnavailable:
                return "llama.cpp could not create a token batch for this model. Try unloading and loading it again."
            case .batchFailed(let code):
                return "llama.cpp could not prepare a token batch (code \(code))."
            case .projectorMissing:
                return "This GGUF model has no matching vision projector. Install its mmproj file from the model's GGUF variants."
            case .visionUnavailable:
                return "The installed projector does not expose image input for this model. Check that the mmproj file matches the GGUF model."
            case .imageUnreadable(let name):
                return "The image \(name) could not be decoded by the GGUF vision runtime. Try a JPEG or PNG image."
            case .multimodalTokenizationFailed(let code):
                return "The GGUF vision runtime could not prepare the image prompt (code \(code))."
            case .multimodalEvaluationFailed(let code):
                return "The GGUF vision runtime could not encode the image (code \(code))."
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
    private var multimodalContext: OpaquePointer?
    private(set) var loadedPath: String?
    private(set) var loadedProjectorPath: String?

    var isLoaded: Bool { model != nil && context != nil }
    var supportsVision: Bool { multimodalContext != nil }

    /// Loads the language GGUF and, when supplied, its paired mmproj file.
    func load(path: String, mmprojPath: String? = nil, settings: Settings) throws {
        if loadedPath == path, loadedProjectorPath == mmprojPath,
           model != nil, context != nil {
            return
        }
        unload()
        _ = Self.backendReady

        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = settings.gpuLayers
        guard let loaded = path.withCString({ llama_model_load_from_file($0, modelParams) }) else {
            throw Failure.modelLoadFailed(path)
        }

        var contextParams = llama_context_default_params()
        contextParams.n_ctx = UInt32(max(512, settings.contextLength))
        contextParams.n_batch = UInt32(max(32, settings.batchSize))
        contextParams.n_threads = Int32(max(1, settings.threads))
        contextParams.n_threads_batch = Int32(max(1, settings.threads))

        guard let created = llama_init_from_model(loaded, contextParams) else {
            llama_model_free(loaded)
            throw Failure.contextFailed
        }

        var loadedMultimodal: OpaquePointer?
        if let mmprojPath {
            guard FileManager.default.fileExists(atPath: mmprojPath) else {
                llama_free(created)
                llama_model_free(loaded)
                throw Failure.projectorMissing
            }
            var multimodalParams = mtmd_context_params_default()
            multimodalParams.use_gpu = true
            multimodalParams.n_threads = Int32(max(1, settings.threads))
            multimodalParams.warmup = true
            loadedMultimodal = mmprojPath.withCString { projector in
                mtmd_init_from_file(projector, loaded, multimodalParams)
            }
            guard let loadedMultimodal else {
                llama_free(created)
                llama_model_free(loaded)
                throw Failure.visionUnavailable
            }
            guard mtmd_support_vision(loadedMultimodal) else {
                mtmd_free(loadedMultimodal)
                llama_free(created)
                llama_model_free(loaded)
                throw Failure.visionUnavailable
            }
        }

        model = loaded
        context = created
        vocab = llama_model_get_vocab(loaded)
        multimodalContext = loadedMultimodal
        loadedPath = path
        loadedProjectorPath = mmprojPath
    }

    /// Frees multimodal resources before the language context and model.
    func unload() {
        if let multimodalContext { mtmd_free(multimodalContext) }
        if let context { llama_free(context) }
        if let model { llama_model_free(model) }
        multimodalContext = nil
        context = nil
        model = nil
        vocab = nil
        loadedPath = nil
        loadedProjectorPath = nil
    }

    /// Streams the reply. Cancelling the stream cancels the token loop at its next iteration.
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

    private func run(turns: [ChatTurn], settings: Settings,
                     emit: @Sendable (String) -> Void) async throws {
        guard let model, let context, let vocab else { throw Failure.notLoaded }

        let imageURLs = turns.flatMap(\.images)
        let marker: String?
        if imageURLs.isEmpty {
            marker = nil
        } else {
            guard let multimodalContext else { throw Failure.projectorMissing }
            guard let markerPointer = mtmd_get_marker(multimodalContext) else {
                throw Failure.visionUnavailable
            }
            marker = String(cString: markerPointer)
        }

        let prompt = try formatPrompt(turns, model: model, mediaMarker: marker)
        llama_memory_clear(llama_get_memory(context), true)

        guard let batch = llama_batch_ext_init(context) else {
            throw Failure.batchUnavailable
        }
        defer { llama_batch_ext_free(batch) }

        var nextPosition: llama_pos = 0
        if imageURLs.isEmpty {
            let tokens = try tokenize(prompt, vocab: vocab)
            let budget = settings.contextLength - settings.maxNewTokens
            guard tokens.count < budget else {
                throw Failure.promptTooLong(tokens: tokens.count, limit: budget)
            }
            try decode(tokens, batch: batch, context: context, batchSize: settings.batchSize,
                       nextPosition: &nextPosition)
        } else {
            guard let multimodalContext else { throw Failure.projectorMissing }
            try evaluateVisionPrompt(prompt, images: imageURLs, multimodal: multimodalContext,
                                     context: context, settings: settings, nextPosition: &nextPosition)
        }

        let sampler = try makeSampler(settings)
        defer { llama_sampler_free(sampler) }

        var pending: [UInt8] = []
        for _ in 0..<settings.maxNewTokens {
            try Task.checkCancellation()
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocab, token) { break }
            pending += piece(for: token, vocab: vocab)
            if let text = Self.takeValidText(&pending) {
                emit(text)
            }

            let next = [token]
            try decode(next, batch: batch, context: context, batchSize: settings.batchSize,
                       nextPosition: &nextPosition)
        }
        if !pending.isEmpty {
            emit(String(decoding: pending, as: UTF8.self))
        }
    }

    private func evaluateVisionPrompt(_ prompt: String, images: [URL], multimodal: OpaquePointer,
                                      context: OpaquePointer, settings: Settings,
                                      nextPosition: inout llama_pos) throws {
        guard let chunks = mtmd_input_chunks_init() else { throw Failure.visionUnavailable }
        defer { mtmd_input_chunks_free(chunks) }

        var wrappers: [mtmd_helper_bitmap_wrapper] = []
        var bitmapPointers: [OpaquePointer?] = []
        defer {
            wrappers.forEach { item in
                if let pointer = item.bitmap { mtmd_bitmap_free(pointer) }
                if let video = item.video_ctx { mtmd_helper_video_free(video) }
            }
        }
        for imageURL in images {
            let options = mtmd_helper_init_opt_default()
            let wrapper = imageURL.path.withCString { path in
                mtmd_helper_bitmap_init_from_file(multimodal, path, false, options)
            }
            wrappers.append(wrapper)
            guard let bitmap = wrapper.bitmap else {
                throw Failure.imageUnreadable(imageURL.lastPathComponent)
            }
            bitmapPointers.append(bitmap)
        }

        let tokenizeStatus: Int32 = prompt.withCString { promptPointer in
            var input = mtmd_input_text()
            input.text = promptPointer
            input.text_len = prompt.utf8.count
            input.add_special = true
            input.parse_special = true
            return bitmapPointers.withUnsafeBufferPointer { buffer in
                mtmd_tokenize(multimodal, chunks, &input, buffer.baseAddress, buffer.count)
            }
        }
        guard tokenizeStatus == 0 else {
            throw Failure.multimodalTokenizationFailed(tokenizeStatus)
        }

        let promptTokens = Int(mtmd_helper_get_n_tokens(chunks))
        let promptBudget = settings.contextLength - settings.maxNewTokens
        guard promptTokens < promptBudget else {
            throw Failure.promptTooLong(tokens: promptTokens, limit: promptBudget)
        }

        let evaluationStatus = mtmd_helper_eval_chunks(
            multimodal, context, chunks, nextPosition, 0,
            Int32(max(32, settings.batchSize)), true, &nextPosition)
        guard evaluationStatus == 0 else {
            throw Failure.multimodalEvaluationFailed(evaluationStatus)
        }
    }

    private func formatPrompt(_ turns: [ChatTurn], model: OpaquePointer,
                              mediaMarker: String?) throws -> String {
        guard let template = llama_model_chat_template(model, nil) else {
            throw Failure.noChatTemplate
        }

        var owned: [UnsafeMutablePointer<CChar>] = []
        defer { owned.forEach { free($0) } }
        var chat: [llama_chat_message] = []
        for turn in turns {
            var content = turn.content
            if let mediaMarker, !turn.images.isEmpty {
                let markers = Array(repeating: mediaMarker, count: turn.images.count).joined(separator: "\n")
                if !content.isEmpty { content += "\n" }
                content += markers
            }
            guard let role = strdup(turn.role), let body = strdup(content) else {
                throw Failure.templateFailed
            }
            owned.append(role)
            owned.append(body)
            chat.append(llama_chat_message(role: UnsafePointer(role), content: UnsafePointer(body)))
        }

        let needed = llama_chat_apply_template(template, chat, chat.count, true, nil, 0)
        guard needed > 0 else { throw Failure.templateFailed }
        var buffer = [CChar](repeating: 0, count: Int(needed) + 1)
        let written = llama_chat_apply_template(template, chat, chat.count, true, &buffer, Int32(buffer.count))
        guard written > 0 else { throw Failure.templateFailed }
        return String(cString: buffer)
    }

    private func tokenize(_ text: String, vocab: OpaquePointer) throws -> [llama_token] {
        let utf8Count = Int32(text.utf8.count)
        var tokens = [llama_token](repeating: 0, count: max(8, Int(utf8Count) + 2))
        var tokenCount: Int32 = 0
        for _ in 0..<2 {
            tokenCount = llama_tokenize(vocab, text, utf8Count, &tokens,
                                       Int32(tokens.count), true, true)
            guard tokenCount < 0, tokenCount != Int32.min else { break }
            tokens = [llama_token](repeating: 0, count: Int(-tokenCount))
        }
        guard tokenCount > 0 else { throw Failure.decodeFailed(tokenCount) }
        return Array(tokens.prefix(Int(tokenCount)))
    }

    private func decode(_ tokens: [llama_token], batch: OpaquePointer, context: OpaquePointer,
                        batchSize: Int, nextPosition: inout llama_pos) throws {
        let safeBatchSize = max(1, batchSize)
        var offset = 0
        while offset < tokens.count {
            let end = min(offset + safeBatchSize, tokens.count)
            llama_batch_ext_clear(batch)
            var lastIndex: Int32 = -1

            for tokenOffset in offset..<end {
                let batchIndex = llama_batch_ext_add_token(batch, 0, tokens[tokenOffset])
                guard batchIndex >= 0 else { throw Failure.batchFailed(batchIndex) }
                var tokenPosition = nextPosition + llama_pos(tokenOffset - offset)
                guard llama_batch_ext_set_pos(batch, batchIndex, &tokenPosition) else {
                    throw Failure.batchFailed(-4)
                }
                lastIndex = batchIndex
            }

            guard lastIndex >= 0 else { throw Failure.batchFailed(-5) }
            if end == tokens.count,
               !llama_batch_ext_set_output_logits(batch, lastIndex, true) {
                throw Failure.batchFailed(-6)
            }
            let status = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
            guard status == 0 else { throw Failure.decodeFailed(status) }
            nextPosition += llama_pos(end - offset)
            offset = end
        }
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

    private func makeSampler(_ settings: Settings) throws -> UnsafeMutablePointer<llama_sampler> {
        guard let chain = llama_sampler_chain_init(llama_sampler_chain_default_params()) else {
            throw Failure.samplerFailed
        }
        let topP = llama_sampler_init_top_p(settings.topP, 1)
        let temperature = llama_sampler_init_temp(settings.temperature)
        let distribution = llama_sampler_init_dist(UInt32.random(in: 0...UInt32.max))
        guard let topP, let temperature, let distribution else {
            if let topP { llama_sampler_free(topP) }
            if let temperature { llama_sampler_free(temperature) }
            if let distribution { llama_sampler_free(distribution) }
            llama_sampler_free(chain)
            throw Failure.samplerFailed
        }
        llama_sampler_chain_add(chain, topP)
        llama_sampler_chain_add(chain, temperature)
        llama_sampler_chain_add(chain, distribution)
        return chain
    }

    /// Returns the longest prefix that is complete UTF-8 and retains an unfinished multi-byte character.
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
