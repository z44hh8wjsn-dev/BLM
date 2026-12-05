import Foundation

/// Validates that a folder holds a loadable local model: one non-empty single-file
/// GGUF model (llama.cpp backend), or an MLX folder with config, tokenizer and weights.
///
/// This lives in its own dependency-free file (Foundation only) so the logic-test
/// bundle can compile it directly. The app links MLX/Metal frameworks whose C++
/// static initializers abort at load on the iOS simulator, so the test bundle must
/// not link the app target at all.
enum ModelFolderValidator {
    enum Error: LocalizedError {
        case invalidRepository(String)
        case insufficientStorage(needGB: Double, freeGB: Double)
        case localOnlyBlocksDownload
        case missingFiles
        case ggufNotSupported
        case noGGUFArtifact
        case unsupportedArchitecture(String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .invalidRepository(let repo):
                return "\u{201C}\(repo)\u{201D} is not a valid Hugging Face repository."
            case .insufficientStorage(let need, let free):
                return String(format: "Not enough free storage. This model needs about %.1f GB; %.1f GB is free.", need, free)
            case .localOnlyBlocksDownload:
                return "Local-only mode is on, so downloads are disabled. Turn it off in Settings to download."
            case .missingFiles:
                return "The model folder is missing a valid GGUF file or the required MLX config, tokenizer, and weights."
            case .ggufNotSupported:
                return "This GGUF folder contains multiple model files. Import one complete single-file GGUF model."
            case .noGGUFArtifact:
                return "No downloadable single-file GGUF was found in this Hugging Face repository."
            case .unsupportedArchitecture(let type):
                return "This model\u2019s architecture \u{201C}\(type)\u{201D} is not supported. Supported: \(ModelDefinition.supportedModelTypes.sorted().joined(separator: ", "))."
            case .cancelled:
                return "Download cancelled."
            }
        }
    }

    /// Checks that a folder holds one supported GGUF file or a supported MLX model.
    /// Returns "gguf" for llama.cpp models, otherwise the config's model_type.
    /// Pure filesystem + JSON check, so it stays off the main actor for testability.
    nonisolated static func validate(folder: URL) throws -> String {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        let ggufFiles: [URL]
        if let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            ggufFiles = enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension.lowercased() == "gguf" }
        } else {
            ggufFiles = []
        }
        if !ggufFiles.isEmpty {
            guard ggufFiles.count == 1 else { throw Error.ggufNotSupported }
            let size = (try? ggufFiles[0].resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0 else { throw Error.missingFiles }
            return "gguf"
        }
        let hasWeights = names.contains { $0.hasSuffix(".safetensors") }
        let hasConfig = names.contains("config.json")
        let hasTokenizer = names.contains("tokenizer.json") || names.contains("tokenizer_config.json") || names.contains("tokenizer.model")
        guard hasWeights, hasConfig, hasTokenizer else { throw Error.missingFiles }

        let data = try Data(contentsOf: folder.appendingPathComponent("config.json"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let type = (object?["model_type"] as? String) ?? "unknown"
        guard ModelDefinition.supportedModelTypes.contains(type) else {
            throw Error.unsupportedArchitecture(type)
        }
        return type
    }
}
