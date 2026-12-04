import Foundation
import MLX
import MLXLLM
import MLXVLM
import MLXLMCommon
import MLXHuggingFace
import HuggingFace
import Tokenizers

/// On-device text generation backed by MLX Swift LM.
/// Only one model is kept resident. Loading a different model unloads the previous one first.
actor InferenceEngine {
    enum Failure: LocalizedError {
        case noModelLoaded
        case loadFailed(String)

        var errorDescription: String? {
            switch self {
            case .noModelLoaded:
                return "No model is loaded. Choose an installed model in Models."
            case .loadFailed(let reason):
                return "The model could not be loaded: \(reason)"
            }
        }
    }

    struct Options: Sendable {
        var maxTokens: Int
        var temperature: Double
    }

    private var container: ModelContainer?
    private(set) var loadedModelID: String?

    init() {
        // Keep MLX's buffer cache small so a 6 GB iPad has room for the app and the system.
        Memory.cacheLimit = 48 * 1024 * 1024
    }

    /// Loads weights and tokenizer from a local folder. No network access happens here.
    func load(modelID: String, directory: URL, vision: Bool) async throws {
        if loadedModelID == modelID, container != nil { return }
        unload()
        do {
            let tokenizer = #huggingFaceTokenizerLoader()
            if vision {
                container = try await VLMModelFactory.shared.loadContainer(from: directory, using: tokenizer)
            } else {
                container = try await LLMModelFactory.shared.loadContainer(from: directory, using: tokenizer)
            }
            loadedModelID = modelID
        } catch {
            throw Failure.loadFailed(error.localizedDescription)
        }
    }

    func unload() {
        container = nil
        loadedModelID = nil
        Memory.clearCache()
    }

    /// Streams text chunks for a full conversation. The KV cache is rebuilt per call,
    /// so each turn is stateless and cannot drift from the stored transcript.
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
}
