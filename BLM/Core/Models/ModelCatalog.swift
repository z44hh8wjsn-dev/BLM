import Foundation

/// A model the app knows how to install and run. Built-in entries come from Hugging Face
/// MLX repositories; imported entries come from a folder the user selected.
struct ModelDefinition: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var name: String
    var publisher: String
    var repo: String?
    var parameterCount: String
    var quantization: String
    var downloadSizeGB: Double
    var contextLength: Int
    var licenseName: String
    var licenseURL: String?
    var summary: String
    var modelType: String
    var isBuiltIn: Bool
    var supportsVision: Bool = false
    /// "MLX" when nil. GGUF entries run through the bundled llama.cpp backend.
    var sourceFormat: String? = nil
    /// Hugging Face pipeline tag for search results, such as "text-generation".
    var pipelineTag: String? = nil
    /// True when the Hub requires accepting a license before download.
    var gated: Bool? = nil
    /// The GGUF language-model file this entry installs. Nil for MLX entries.
    var ggufFileName: String? = nil
    /// Optional multimodal projector stored beside the language GGUF. Enables real GGUF image input.
    var ggufProjectorFileName: String? = nil

    enum RuntimeStatus: Equatable {
        case ready
        case checkAfterDownload
        case unsupported(String)
    }

    /// Whether this build can run the model. Search results cannot be checked until their files exist.
    var runtimeStatus: RuntimeStatus {
        if sourceFormat == "GGUF" {
            return GGUFRuntime.isInferenceAvailable ? .checkAfterDownload : .unsupported(GGUFRuntime.unavailableReason)
        }
        if sourceFormat == "Other" {
            return .unsupported("This model is not MLX or GGUF, so this app cannot run it.")
        }
        if modelType.isEmpty { return .checkAfterDownload }
        if ModelDefinition.supportedModelTypes.contains(modelType) { return .ready }
        return .unsupported("The \(modelType) architecture is not supported by the bundled MLX backend.")
    }

    /// True unless the runtime status says this build cannot run the model.
    var isRunnableHere: Bool {
        if case .unsupported = runtimeStatus { return false }
        return true
    }

    /// False when the size is not known yet. Size-based checks are skipped in that case.
    var sizeKnown: Bool { downloadSizeGB > 0 }

    /// Capabilities this build can actually use. Vision is only listed when a vision backend is bundled.
    var capabilityLabels: [String] {
        if supportsVision { return ["Text", "Vision", "Multimodal", "Document understanding"] }
        return ["Text", "Document understanding"]
    }

    var parameterBillions: Double {
        Double(parameterCount.replacingOccurrences(of: "B", with: "")) ?? 0
    }

    var sizeLabel: String {
        guard sizeKnown else { return "Size unavailable" }
        return downloadSizeGB < 0.1 ? "<0.1 GB" : String(format: "~%.1f GB", downloadSizeGB)
    }

    var huggingFaceURL: URL? {
        repo.flatMap { URL(string: "https://huggingface.co/\($0)") }
    }
}

extension ModelDefinition {
    /// Architectures the bundled MLX Swift LM build can instantiate.
    /// Vision-language architectures in the pinned mlx-swift-lm 3.32.3 VLM registry.
    /// A model is only run as a vision model when its config.json also declares vision_config.
    static let visionModelTypes: Set<String> = ["qwen2_vl", "qwen2_5_vl", "qwen3_vl", "smolvlm", "gemma3", "idefics3", "lfm2_vl"]

    static let supportedModelTypes: Set<String> = Set(["llama", "gemma3_text", "gemma3", "qwen2", "qwen3"]).union(visionModelTypes)

    static let builtIn: [ModelDefinition] = [
        ModelDefinition(
            id: "llama32-1b", name: "Llama 3.2 1B Instruct", publisher: "Meta · MLX Community",
            repo: "mlx-community/Llama-3.2-1B-Instruct-4bit", parameterCount: "1B", quantization: "4-bit",
            downloadSizeGB: 0.7, contextLength: 131_072,
            licenseName: "Llama 3.2 Community License", licenseURL: "https://www.llama.com/llama3_2/license/",
            summary: "Fast, compact general assistant. The safest starting point on 6 GB.",
            modelType: "llama", isBuiltIn: true),
        ModelDefinition(
            id: "qwen3-1_7b", name: "Qwen3 1.7B", publisher: "Alibaba · MLX Community",
            repo: "mlx-community/Qwen3-1.7B-4bit", parameterCount: "1.7B", quantization: "4-bit",
            downloadSizeGB: 1.0, contextLength: 32_768,
            licenseName: "Apache 2.0", licenseURL: "https://www.apache.org/licenses/LICENSE-2.0",
            summary: "Strong reasoning for its size. Emits a thinking section, which BLM hides from the reply.",
            modelType: "qwen3", isBuiltIn: true),
        ModelDefinition(
            id: "gemma3-1b", name: "Gemma 3 1B IT", publisher: "Google · MLX Community",
            repo: "mlx-community/gemma-3-1b-it-4bit", parameterCount: "1B", quantization: "4-bit",
            downloadSizeGB: 0.8, contextLength: 32_768,
            licenseName: "Gemma Terms of Use", licenseURL: "https://ai.google.dev/gemma/terms",
            summary: "Lightweight instruction model for everyday questions and short writing.",
            modelType: "gemma3_text", isBuiltIn: true),
        ModelDefinition(
            id: "llama32-3b", name: "Llama 3.2 3B Instruct", publisher: "Meta · MLX Community",
            repo: "mlx-community/Llama-3.2-3B-Instruct-4bit", parameterCount: "3B", quantization: "4-bit",
            downloadSizeGB: 1.8, contextLength: 131_072,
            licenseName: "Llama 3.2 Community License", licenseURL: "https://www.llama.com/llama3_2/license/",
            summary: "Stronger writing and reasoning. Tight on 6 GB, so close other apps first.",
            modelType: "llama", isBuiltIn: true),
        // Repository IDs are taken from the pinned mlx-swift-lm VLM registry. Sizes and context lengths
        // are estimates; confirm them on the model card before relying on them.
        ModelDefinition(
            id: "qwen2-vl-2b", name: "Qwen2-VL 2B Instruct", publisher: "Alibaba · MLX Community",
            repo: "mlx-community/Qwen2-VL-2B-Instruct-4bit", parameterCount: "2B", quantization: "4-bit",
            downloadSizeGB: 1.5, contextLength: 32_768,
            licenseName: "Apache 2.0", licenseURL: "https://www.apache.org/licenses/LICENSE-2.0",
            summary: "Vision-language model. Answers questions about photos and screenshots.",
            modelType: "qwen2_vl", isBuiltIn: true, supportsVision: true),
        ModelDefinition(
            id: "smolvlm-2b", name: "SmolVLM 2B Instruct", publisher: "Hugging Face · MLX Community",
            repo: "mlx-community/SmolVLM-Instruct-4bit", parameterCount: "2B", quantization: "4-bit",
            downloadSizeGB: 1.4, contextLength: 8_192,
            licenseName: "Apache 2.0", licenseURL: "https://www.apache.org/licenses/LICENSE-2.0",
            summary: "Compact vision-language model for images with short answers.",
            modelType: "smolvlm", isBuiltIn: true, supportsVision: true)
    ]
}
