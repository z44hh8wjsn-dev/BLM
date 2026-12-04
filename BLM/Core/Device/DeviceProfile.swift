import Foundation

enum ModelFit: String, Codable, Sendable {
    case comfortable, tight, notRecommended, unknown

    var label: String {
        switch self {
        case .comfortable: return "Comfortable"
        case .tight: return "Tight"
        case .notRecommended: return "Not recommended"
        case .unknown: return "Size unknown"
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

    /// Extra memory for a vision encoder and image activations. An estimate, not a measurement.
    static let visionOverheadGB = 0.8

    /// Rough runtime estimate: weights, plus about 20% overhead, plus a KV-cache allowance,
    /// plus about 1.2 GB for the app and system. Real usage depends on context length and load.
    func peakEstimateGB(for model: ModelDefinition) -> Double {
        let base = model.downloadSizeGB * 1.2 + 0.5 + 1.2
        return model.supportsVision ? base + Self.visionOverheadGB : base
    }

    func fit(for model: ModelDefinition) -> ModelFit {
        guard model.sizeKnown else { return .unknown }
        let peak = peakEstimateGB(for: model)
        if peak <= physicalMemoryGB * 0.6 { return .comfortable }
        if peak <= physicalMemoryGB * 0.8 { return .tight }
        return .notRecommended
    }

    /// Free space needed to download and unpack a model. Same allowance as the download check.
    func storageNeedGB(for model: ModelDefinition) -> Double {
        model.downloadSizeGB * 1.2 + 0.2
    }

    /// A warning shown before download when free space is short. Nil means nothing to warn about.
    func storageWarning(for model: ModelDefinition) -> String? {
        guard model.sizeKnown else { return nil }
        let freeGB = Double(freeStorageBytes) / 1_000_000_000
        let needed = storageNeedGB(for: model)
        guard freeGB < needed else { return nil }
        return String(format: "Needs about %.1f GB free. This iPad has %.1f GB available.", needed, freeGB)
    }

    /// A warning about runtime memory. These are estimates, and iOS can still close the app under pressure.
    func memoryWarning(for model: ModelDefinition) -> String? {
        guard model.sizeKnown else { return nil }
        let peak = peakEstimateGB(for: model)
        switch fit(for: model) {
        case .comfortable, .unknown:
            return nil
        case .tight:
            return String(format: "Tight on memory: about %.1f GB needed of %.0f GB. Close other apps before loading.", peak, physicalMemoryGB)
        case .notRecommended:
            return String(format: "Likely too large: about %.1f GB needed of %.0f GB. iOS may close the app while it loads.", peak, physicalMemoryGB)
        }
    }

    /// Heuristic categories. None of these come from benchmark data.
    func recommendations(from models: [ModelDefinition]) -> [ModelRecommendation] {
        let fitting = models.filter { $0.sizeKnown && $0.supportsVision == false && fit(for: $0) != .notRecommended }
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
