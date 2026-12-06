import Foundation

/// Reports the real runtime capabilities compiled into this build.
enum GGUFRuntime {
    static var isInferenceAvailable: Bool {
        #if canImport(LlamaSwift)
        return true
        #else
        return false
        #endif
    }

    static var isVisionAvailable: Bool {
        #if canImport(LlamaSwift)
        return true
        #else
        return false
        #endif
    }

    static let unavailableReason = "GGUF inference is unavailable in this build because the llama.cpp runtime is not linked."
    static let visionUnavailableReason = "GGUF image input needs a matching mmproj file and a llama.cpp build with libmtmd support."
}
