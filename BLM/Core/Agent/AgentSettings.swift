import Foundation

/// A model's job in agent mode. The Leader plans and reviews. Builders carry out tasks.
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
        case .leader: return "Plans the work, reviews the Builders, and writes the final answer."
        case .builder: return "Carries out the tasks the Leader assigns."
        }
    }
}

/// The single source of truth for the saved team and whether Agent Chat is switched on.
/// Visibility of the sidebar entry is computed from this plus the installed models.
@MainActor
final class AgentSettings: ObservableObject {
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
        persistRoles()
    }

    /// Clears the team and switches Agent Chat off. Agent conversations are kept.
    func reset() {
        roles = [:]
        isEnabled = false
        persistRoles()
    }

    private func persistRoles() {
        if let data = try? JSONEncoder().encode(roles) {
            UserDefaults.standard.set(data, forKey: Keys.roles)
        }
    }
}
