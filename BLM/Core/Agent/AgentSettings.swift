import Foundation

/// A model's job in agent mode. Leaders decide which model does which job. Builders write and review code.
enum AgentRole: String, CaseIterable, Identifiable, Codable {
    case none
    case leader
    case builder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Off"
        case .leader: return "Leader"
        case .builder: return "Builder"
        }
    }

    var summary: String {
        switch self {
        case .none: return "Not part of the agent."
        case .leader: return "Decides which model does which job."
        case .builder: return "Writes and reviews code."
        }
    }
}

/// Agent mode setup: whether it is on, and each installed model's role. Stored on this iPad only.
@MainActor
final class AgentSettings: ObservableObject {
    static let minimumModels = 3

    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Keys.enabled) }
    }

    @Published private(set) var roles: [String: AgentRole]

    private enum Keys {
        static let enabled = "blm.agent.enabled"
        static let roles = "blm.agent.roles"
    }

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: Keys.enabled)
        if let data = UserDefaults.standard.data(forKey: Keys.roles),
           let decoded = try? JSONDecoder().decode([String: AgentRole].self, from: data) {
            roles = decoded
        } else {
            roles = [:]
        }
    }

    func role(for modelID: String) -> AgentRole {
        roles[modelID] ?? .none
    }

    func setRole(_ role: AgentRole, for modelID: String) {
        var updated = roles
        updated[modelID] = role == .none ? nil : role
        roles = updated
        if let data = try? JSONEncoder().encode(roles) {
            UserDefaults.standard.set(data, forKey: Keys.roles)
        }
    }

    /// Why agent mode cannot run yet, or nil when it is ready.
    nonisolated static func requirement(installedCount: Int, hasLeader: Bool) -> String? {
        if installedCount < minimumModels {
            return "You need to download at least \(minimumModels) models before agent mode can run."
        }
        if !hasLeader {
            return "Choose one model as the Leader."
        }
        return nil
    }
}
