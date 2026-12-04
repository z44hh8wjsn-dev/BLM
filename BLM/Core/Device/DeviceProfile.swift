import Foundation

enum ModelFit: String, Codable, Sendable {
    case comfortable, tight, notRecommended

    var label: String {
        switch self {
        case .comfortable: return "Comfortable"
        case .tight: return "Tight"
        case .notRecommended: return "Not recommended"
        }
    }
}

struct ModelRecommendation: Identifiable, Sendable {
    let category: String
    let model: ModelDefinition?
    let reason: String
    var id: String { category }
}

/// Hardware snapshot plus heuristic model-fit logic.
/// The fit estimate is deliberately conservative: it is a planning heuristic, not a guarantee.
struct DeviceProfile: Sendable {
    let machineIdentifier: String
    let physicalMemoryGB: Double
    let systemVersion: String
    let freeStorageBytes: Int64
    let totalStorageBytes: Int64

    static func current() -> DeviceProfile {
        var system = utsname()
        uname(&system)
        let machine = withUnsafePointer(to: &system.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
        }
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        return DeviceProfile(
            machineIdentifier: machine,
            physicalMemoryGB: Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824,
            systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            freeStorageBytes: Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0),
            totalStorageBytes: Int64(values?.volumeTotalCapacity ?? 0))
    }

    /// Rough runtime estimate: weights, plus about 20% overhead, plus a KV-cache allowance,
    /// plus about 1.2 GB for the app and system. Real usage depends on context length and load.
    /// Extra memory for a vision encoder and image activations. An estimate, not a measurement.
    static let visionOverheadGB = 0.8

    func peakEstimateGB(for model: ModelDefinition) -> Double {
        let base = model.downloadSizeGB * 1.2 + 0.5 + 1.2
        return model.supportsVision ? base + Self.visionOverheadGB : base
    }

    func fit(for model: ModelDefinition) -> ModelFit {
        let peak = peakEstimateGB(for: model)
        if peak <= physicalMemoryGB * 0.6 { return .comfortable }
        if peak <= physicalMemoryGB * 0.8 { return .tight }
        return .notRecommended
    }

    /// Heuristic categories. None of these come from benchmark data.
    func recommendations(from models: [ModelDefinition]) -> [ModelRecommendation] {
        let fitting = models.filter { $0.supportsVision == false && fit(for: $0) != .notRecommended }
        let comfortable = fitting.filter { fit(for: $0) == .comfortable }
        let pool = comfortable.isEmpty ? fitting : comfortable

        let bestOverall = pool.max { $0.parameterBillions < $1.parameterBillions }
        let fastest = pool.min { $0.downloadSizeGB < $1.downloadSizeGB }
        let lowestMemory = pool.min { peakEstimateGB(for: $0) < peakEstimateGB(for: $1) }
        let bestWriting = fitting.max { $0.parameterBillions < $1.parameterBillions }
        let vision = models.first { $0.supportsVision && fit(for: $0) != .notRecommended }

        return [
            ModelRecommendation(category: "Best overall", model: bestOverall,
                                reason: "Largest model that stays comfortably within memory estimates."),
            ModelRecommendation(category: "Fastest", model: fastest,
                                reason: "Smallest download, so the lowest per-token work."),
            ModelRecommendation(category: "Lowest memory", model: lowestMemory,
                                reason: "Smallest estimated runtime footprint."),
            ModelRecommendation(category: "Best writing", model: bestWriting,
                                reason: "Largest model that fits. Expect slower replies."),
            ModelRecommendation(category: "Best vision", model: vision,
                                reason: vision == nil ? "No vision-capable model is supported in this build yet." : "Vision-capable model."),
            ModelRecommendation(category: "Lightweight", model: fastest,
                                reason: "Best for quick questions and battery life.")
        ]
    }
}
