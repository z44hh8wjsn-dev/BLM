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

    var parameterBillions: Double {
        Double(parameterCount.replacingOccurrences(of: "B", with: "")) ?? 0
    }

    var sizeLabel: String {
        downloadSizeGB < 0.1 ? "<0.1 GB" : String(format: "~%.1f GB", downloadSizeGB)
    }

    var huggingFaceURL: URL? {
        repo.flatMap { URL(string: "https://huggingface.co/\($0)") }
    }
}

extension ModelDefinition {
    /// Architectures the bundled MLX Swift LM build can instantiate.
    static let supportedModelTypes: Set<String> = ["llama", "gemma3_text", "gemma3", "qwen2", "qwen3"]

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
            modelType: "llama", isBuiltIn: true)
    ]
}
