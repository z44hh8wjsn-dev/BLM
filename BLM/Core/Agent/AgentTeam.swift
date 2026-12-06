import Foundation

/// One member of the team: a model with a role.
struct AgentMember: Equatable, Identifiable {
    let id: String
    let name: String
    let role: AgentRole
}

/// The result of checking the saved team against the installed models.
enum AgentTeamStatus: Equatable {
    case ready(leader: AgentMember, builders: [AgentMember])
    case incomplete([String])

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var problems: [String] {
        if case .incomplete(let items) = self { return items }
        return []
    }
}

/// Checks the saved team. Agent Chat is only available when this returns `.ready`.
enum AgentTeamValidator {
    /// A team needs one Leader and one Builder, so two installed models is the minimum.
    static let minimumInstalledModels = 2

    static func status(roles: [String: AgentRole], models: [ModelDefinition], installed: Set<String>) -> AgentTeamStatus {
        var problems: [String] = []
        let byID = Dictionary(models.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let assigned = roles.filter { $0.value != .none }

        if assigned.keys.contains(where: { byID[$0] == nil }) {
            problems.append("A model in the team is no longer in the library. Choose a replacement.")
        }
        let leaders = assigned.filter { $0.value == .leader }.keys.compactMap { byID[$0] }
        let builders = assigned.filter { $0.value == .builder }.keys.compactMap { byID[$0] }
            .sorted { $0.name < $1.name }

        if leaders.isEmpty { problems.append("Choose one Leader.") }
        if leaders.count > 1 { problems.append("Choose only one Leader. You have \(leaders.count).") }
        if builders.isEmpty { problems.append("Choose at least one Builder.") }
        if installed.count < minimumInstalledModels {
            problems.append("Download at least \(minimumInstalledModels) models. You have \(installed.count).")
        }
        for id in assigned.keys.sorted() {
            guard let model = byID[id] else { continue }
            if !installed.contains(id) {
                problems.append("\(model.name) is not installed. Download it or remove it from the team.")
            } else if !model.isRunnableHere {
                problems.append("\(model.name) cannot run in this app. Remove it from the team.")
            }
        }

        if problems.isEmpty, leaders.count == 1, let leader = leaders.first {
            return .ready(
                leader: AgentMember(id: leader.id, name: leader.name, role: .leader),
                builders: builders.map { AgentMember(id: $0.id, name: $0.name, role: .builder) })
        }
        var seen = Set<String>()
        let unique = problems.filter { seen.insert($0).inserted }
        return .incomplete(unique)
    }

    /// Whether the Agent Chat sidebar entry should be shown.
    static func chatAvailable(enabled: Bool, status: AgentTeamStatus) -> Bool {
        enabled && status.isReady
    }
}
