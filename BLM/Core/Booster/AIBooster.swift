import Foundation

/// The three booster modes. Each one changes memory use or context size, and says so. None of them
/// claims a faster model.
enum BoosterMode: String, CaseIterable, Identifiable {
    case balanced
    case performance
    case memorySaver

    var id: String { rawValue }

    var title: String {
        switch self {
        case .balanced: return "Balanced"
        case .performance: return "Performance"
        case .memorySaver: return "Memory Saver"
        }
    }

    var summary: String {
        switch self {
        case .balanced:
            return "Keeps the model loaded between replies, uses the normal context budget, and a 256 MB MLX cache limit."
        case .performance:
            return "Allows a 1.5x context budget and a 512 MB MLX cache, so longer chats keep more history. Only used when this iPad has the memory for it. The model's speed is not changed."
        case .memorySaver:
            return "Allows half the context budget, a 64 MB MLX cache, and unloads the model after each reply. The next reply loads it again, which adds a delay."
        }
    }

    /// Multiplier applied to the conversation context budget.
    var contextScale: Double {
        switch self {
        case .balanced: return 1.0
        case .performance: return 1.5
        case .memorySaver: return 0.5
        }
    }

    var unloadsAfterReply: Bool {
        self == .memorySaver
    }
}

/// Thermal state, reduced to the levels the booster acts on.
enum ThermalLevel: Equatable {
    case nominal
    case fair
    case serious
    case critical
}

/// What the booster applies for one reply, and why.
struct BoosterDecision: Equatable {
    /// The mode the user asked for, or Automatic's choice.
    let requested: BoosterMode
    /// The mode that will actually run. It can be lower than requested when memory or heat requires it.
    let mode: BoosterMode
    let reason: String
    let cacheLimitBytes: Int
}

/// Real measurements and booster settings. Token counts and times come from MLX's completion info.
/// Memory decisions use MLX's measured active memory and the device's physical memory.
@MainActor
final class AIBooster: ObservableObject {
    struct RunRecord: Equatable {
        /// Generated tokens, from MLX's completion info.
        let tokens: Int
        /// Seconds spent generating, from MLX's completion info. Excludes prompt processing.
        let generateSeconds: Double
        let promptSeconds: Double

        var tokensPerSecond: Double { generateSeconds > 0 ? Double(tokens) / generateSeconds : 0 }
    }

    private static let maxRecords = 30
    private static let gigabyte = 1_073_741_824.0

    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Keys.enabled) }
    }
    @Published var mode: BoosterMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Keys.mode) }
    }
    @Published var automatic: Bool {
        didSet { UserDefaults.standard.set(automatic, forKey: Keys.automatic) }
    }
    @Published private(set) var runs: [RunRecord] = []

    private enum Keys {
        static let enabled = "blm.booster.enabled"
        static let mode = "blm.booster.mode"
        static let automatic = "blm.booster.automatic"
    }

    init() {
        let defaults = UserDefaults.standard
        isEnabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        mode = defaults.string(forKey: Keys.mode).flatMap(BoosterMode.init(rawValue:)) ?? .balanced
        automatic = defaults.bool(forKey: Keys.automatic)
    }

    /// The decision for a reply. `modelGB` is the model's size when known. `mlxActiveBytes` is MLX's measured active memory.
    func decision(modelGB: Double?, mlxActiveBytes: Int) -> BoosterDecision {
        Self.resolve(enabled: isEnabled, mode: mode, automatic: automatic,
                     physicalGB: Self.physicalMemoryGB, thermal: Self.currentThermal,
                     modelGB: modelGB, activeBytes: mlxActiveBytes)
    }

    /// The pure decision rules. Never raises a setting above what memory and heat allow.
    static func resolve(enabled: Bool, mode: BoosterMode, automatic: Bool, physicalGB: Double,
                        thermal: ThermalLevel, modelGB: Double?, activeBytes: Int) -> BoosterDecision {
        guard enabled else {
            return BoosterDecision(requested: .balanced, mode: .balanced,
                                   reason: "Booster is off. Balanced settings apply.",
                                   cacheLimitBytes: cacheLimit(for: .balanced))
        }
        let hot = thermal == .serious || thermal == .critical
        let requested = automatic ? (hot ? BoosterMode.memorySaver : .balanced) : mode
        var applied = requested
        var reason = automatic
            ? (hot ? "Automatic: the device is hot, so Memory Saver is used." : "Automatic: Balanced is used.")
            : "Mode chosen in settings."

        if applied == .performance {
            if physicalGB < 8 {
                applied = .balanced
                reason = "Performance needs at least 8 GB of memory on this iPad. Using Balanced."
            } else if hot {
                applied = .balanced
                reason = "The device is warm. Using Balanced."
            } else if let modelGB, estimatedGB(modelGB) > physicalGB * 0.7 {
                applied = .balanced
                reason = "This model is large for this iPad's memory. Using Balanced."
            }
        }

        let physicalBytes = physicalGB * gigabyte
        if activeBytes > 0, Double(activeBytes) > physicalBytes * 0.7 {
            applied = .memorySaver
            reason = "MLX is holding a large share of memory right now. Using Memory Saver."
        }

        if let modelGB, estimatedGB(modelGB) > physicalGB * 0.9 {
            reason += " This model may still exceed this iPad's memory."
        }
        return BoosterDecision(requested: requested, mode: applied, reason: reason,
                               cacheLimitBytes: cacheLimit(for: applied))
    }

    /// A rough peak estimate for a model: its weights, plus runtime overhead. Used only to choose conservative modes.
    static func estimatedGB(_ modelGB: Double) -> Double {
        modelGB * 1.2 + 1.5
    }

    static func cacheLimit(for mode: BoosterMode) -> Int {
        switch mode {
        case .memorySaver: return 64 * 1024 * 1024
        case .balanced: return 256 * 1024 * 1024
        case .performance: return 512 * 1024 * 1024
        }
    }

    /// Average generated tokens per second, weighted by generation time.
    var averageTokensPerSecond: Double? {
        let seconds = runs.reduce(0) { $0 + $1.generateSeconds }
        guard seconds > 0 else { return nil }
        return Double(runs.reduce(0) { $0 + $1.tokens }) / seconds
    }

    func record(tokens: Int, generateSeconds: Double, promptSeconds: Double) {
        guard tokens > 0, generateSeconds > 0 else { return }
        runs.append(RunRecord(tokens: tokens, generateSeconds: generateSeconds, promptSeconds: promptSeconds))
        if runs.count > Self.maxRecords {
            runs.removeFirst(runs.count - Self.maxRecords)
        }
    }

    func clearMeasurements() {
        runs = []
    }

    func resetSettings() {
        isEnabled = true
        mode = .balanced
        automatic = false
    }

    static var physicalMemoryGB: Double {
        Double(ProcessInfo.processInfo.physicalMemory) / gigabyte
    }

    static var currentThermal: ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .serious
        }
    }

    static var thermalDescription: String {
        switch currentThermal {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        }
    }
}
