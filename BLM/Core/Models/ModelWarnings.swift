import Foundation

/// A warning shown on a model card. Warnings estimate; they do not guarantee how a model will run.
struct ModelWarning: Equatable, Identifiable {
    enum Level: Int, Comparable {
        case info = 0
        case caution = 1
        case blocking = 2

        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let level: Level
    let text: String

    var id: String { text }
}

/// Builds the PocketPal-style warnings for a model from its metadata, this device's estimates,
/// and whether it is already installed.
enum ModelWarnings {
    /// Pipeline tags of models that answer chat prompts.
    static let chatPipelines: Set<String> = [
        "text-generation", "image-text-to-text", "text2text-generation", "conversational"
    ]

    static func evaluate(_ model: ModelDefinition, device: DeviceProfile, installed: Bool) -> [ModelWarning] {
        var result: [ModelWarning] = []

        if let tag = model.pipelineTag, !chatPipelines.contains(tag) {
            result.append(ModelWarning(level: .blocking, text: "Not a chat model (\(tag)). It may not answer prompts."))
        }

        switch model.runtimeStatus {
        case .unsupported(let reason):
            result.append(ModelWarning(level: .blocking, text: reason))
        case .checkAfterDownload:
            result.append(ModelWarning(level: .info, text: "Compatibility is confirmed after download."))
        case .ready:
            break
        }

        if !model.sizeKnown {
            result.append(ModelWarning(level: .info, text: "Size not reported. Check the model page before downloading."))
        }

        if !installed {
            if let memory = device.memoryWarning(for: model) {
                let level: ModelWarning.Level = device.fit(for: model) == .notRecommended ? .blocking : .caution
                result.append(ModelWarning(level: level, text: memory))
            }
            if let storage = device.storageWarning(for: model) {
                result.append(ModelWarning(level: .caution, text: storage))
            }
        }

        if model.gated == true {
            result.append(ModelWarning(level: .info, text: "Gated. Accept the license on Hugging Face before downloading."))
        }

        return result.sorted { $0.level > $1.level }
    }

    /// True when a download should ask the user to confirm first.
    static func needsConfirmation(_ warnings: [ModelWarning]) -> Bool {
        warnings.contains { $0.level >= .caution }
    }
}
