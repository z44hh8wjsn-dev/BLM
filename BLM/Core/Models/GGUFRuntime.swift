import Foundation

/// Reports whether GGUF inference is available in this build. Downloads work either way.
/// Inference needs the llama.cpp framework to be linked. See Core/Engine/LlamaEngine.swift.
enum GGUFRuntime {
    static var isInferenceAvailable: Bool {
        #if canImport(llama)
        return true
        #else
        return false
        #endif
    }

    static let unavailableReason = "GGUF downloads work. Inference is unavailable until the llama.cpp framework is linked into this build."
}
