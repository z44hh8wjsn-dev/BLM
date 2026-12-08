import Foundation

/// Dependency-free diagnosis for common local-model failures. This never retries a
/// generation or changes model settings automatically; it explains safe next steps.
enum AutoErrorDetector {
    struct Diagnosis: Equatable {
        let title: String
        let explanation: String
        let actions: [String]
        var formatted: String {
            ([title, explanation] + actions.map { "• \($0)" }).joined(separator: "\n")
        }
    }

    static func diagnose(_ message: String) -> Diagnosis {
        let value = message.lowercased()
        if containsAny(value, ["out of memory", "memory pressure", "failed to allocate", "metal buffer"]) {
            return Diagnosis(title: "Memory limit reached",
                explanation: "The model or context needs more memory than iPadOS can currently provide.",
                actions: ["Unload other models and close unused apps.", "Choose a smaller or more heavily quantized model.", "Lower the context length and maximum reply length."])
        }
        if containsAny(value, ["network", "offline", "timed out", "not connected", "could not connect"]) {
            return Diagnosis(title: "Connection problem",
                explanation: "BLM could not complete a network request.",
                actions: ["Check the iPad's internet connection.", "Retry the download or request.", "If a repository requires access, verify its token in Settings."])
        }
        if containsAny(value, ["unsupported model", "unknown architecture", "model type", "not supported"]) {
            return Diagnosis(title: "Unsupported model",
                explanation: "This model architecture or file format is not supported by the active runtime.",
                actions: ["Check the model card for its architecture and required files.", "Use a model explicitly marked runnable by BLM.", "GGUF vision also requires a compatible mmproj file."])
        }
        if containsAny(value, ["mmproj", "projector", "multimodal", "vision encoder"]) {
            return Diagnosis(title: "Vision setup problem",
                explanation: "The selected model's image encoder could not be prepared.",
                actions: ["Download the matching projector for this exact model.", "Check that the model supports image input.", "Try a smaller image and retry."])
        }
        if containsAny(value, ["permission", "denied", "not authorized"]) {
            return Diagnosis(title: "Permission needed",
                explanation: "iPadOS did not grant a permission required by this feature.",
                actions: ["Open Settings → BLM and review the requested permission.", "Return to BLM and try again."])
        }
        if containsAny(value, ["cancelled", "canceled"]) {
            return Diagnosis(title: "Operation cancelled",
                explanation: "The operation stopped before it finished.",
                actions: ["Retry when the app is ready."])
        }
        return Diagnosis(title: "BLM encountered an error",
            explanation: message.isEmpty ? "No additional error details were provided." : message,
            actions: ["Retry once.", "If it repeats, check the model's compatibility and available storage."])
    }

    private static func containsAny(_ value: String, _ fragments: [String]) -> Bool {
        fragments.contains { value.contains($0) }
    }
}
