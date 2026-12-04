import Foundation

/// Validates that a folder holds a loadable MLX model.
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
        case unsupportedArchitecture(String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .invalidRepository(let repo):
                return "“\(repo)” is not a valid Hugging Face repository."
            case .insufficientStorage(let need, let free):
                return String(format: "Not enough free storage. This model needs about %.1f GB; %.1f GB is free.", need, free)
            case .localOnlyBlocksDownload:
                return "Local-only mode is on, so downloads are disabled. Turn it off in Settings to download."
            case .missingFiles:
                return "The folder is missing config.json, tokenizer files, or .safetensors weights."
            case .ggufNotSupported:
                return "GGUF files are not supported. Choose an MLX-format model folder (.safetensors)."
            case .unsupportedArchitecture(let type):
                return "This model’s architecture “\(type)” is not supported. Supported: \(ModelDefinition.supportedModelTypes.sorted().joined(separator: ", "))."
            case .cancelled:
                return "Download cancelled."
            }
        }
    }

    /// Checks that a folder holds a loadable MLX model. Returns the config's model_type.
    /// Pure filesystem + JSON check, so it stays off the main actor for testability.
    nonisolated static func validate(folder: URL) throws -> String {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        if names.contains(where: { $0.lowercased().hasSuffix(".gguf") }) {
            throw Error.ggufNotSupported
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
