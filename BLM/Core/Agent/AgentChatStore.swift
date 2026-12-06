import Foundation

/// One step in an agent turn, recorded from the real orchestration. Private reasoning is never stored here.
struct AgentActivity: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case leaderAnalyzing
        case leaderPlan
        case taskAssigned
        case builderRunning
        case leaderReview
        case revisionRequested
        case finalAnswer
        case note
        case stopped
        case failed
    }

    enum Status: String, Codable {
        case running
        case done
        case failed
    }

    let id: UUID
    let kind: Kind
    let agentName: String
    let modelName: String
    let role: String
    let task: String?
    var status: Status
    var seconds: Double?
    var detail: String?
    let date: Date
}

struct AgentChatMessage: Codable, Identifiable, Equatable {
    let id: UUID
    let isUser: Bool
    let text: String
    let activity: [AgentActivity]
    let createdAt: Date

    init(isUser: Bool, text: String, activity: [AgentActivity] = [], id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.isUser = isUser
        self.text = text
        self.activity = activity
        self.createdAt = createdAt
    }
}

struct AgentConversation: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var messages: [AgentChatMessage]
    let createdAt: Date
    var updatedAt: Date
}

/// Agent Chat conversations, kept apart from regular chat history. Saved as one JSON file.
/// An unreadable file is moved aside, never overwritten. Team changes never touch this store.
@MainActor
final class AgentChatStore: ObservableObject {
    static let defaultTitle = "New Agent Chat"
    private static let selectionKey = "blm.agent.selectedConversation"

    @Published private(set) var conversations: [AgentConversation]
    @Published var selectedID: UUID? {
        didSet { persistSelection() }
    }
    /// Set when the saved file could not be read. The unreadable file is kept on disk.
    @Published private(set) var recoveryNotice: String?
    /// Set when the latest save failed. Cleared by the next successful save.
    @Published private(set) var saveError: String?

    private let fileURL: URL

    init(fileURL: URL = AppPaths.support.appendingPathComponent("AgentChats.json")) {
        self.fileURL = fileURL
        var loaded: [AgentConversation] = []
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                loaded = try JSONDecoder().decode([AgentConversation].self, from: Data(contentsOf: fileURL))
            } catch {
                let backup = fileURL.deletingLastPathComponent()
                    .appendingPathComponent("AgentChats.unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: fileURL, to: backup)
                recoveryNotice = "Saved Agent Chats could not be read. The original file was kept as \(backup.lastPathComponent)."
            }
        }
        conversations = loaded.sorted { $0.updatedAt > $1.updatedAt }
        let saved = UserDefaults.standard.string(forKey: Self.selectionKey).flatMap(UUID.init(uuidString:))
        selectedID = conversations.contains { $0.id == saved } ? saved : conversations.first?.id
    }

    var selected: AgentConversation? {
        conversations.first { $0.id == selectedID }
    }

    @discardableResult
    func create() -> UUID {
        let now = Date()
        let conversation = AgentConversation(id: UUID(), title: Self.defaultTitle, messages: [],
                                             createdAt: now, updatedAt: now)
        conversations.insert(conversation, at: 0)
        selectedID = conversation.id
        save()
        return conversation.id
    }

    func selectOrCreate() {
        if selected == nil {
            if let first = conversations.first {
                selectedID = first.id
            } else {
                create()
            }
        }
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update(id) { $0.title = trimmed }
    }

    /// Deletes one Agent Chat. Regular chat history and the saved team are not touched.
    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        if selectedID == id { selectedID = conversations.first?.id }
        save()
    }

    func append(_ message: AgentChatMessage, to id: UUID) {
        update(id) { conversation in
            if message.isUser, conversation.title == Self.defaultTitle {
                conversation.title = String(message.text.prefix(40))
            }
            conversation.messages.append(message)
        }
    }

    private func update(_ id: UUID, _ change: (inout AgentConversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        change(&conversations[index])
        conversations[index].updatedAt = Date()
        save()
    }

    private func persistSelection() {
        if let selectedID {
            UserDefaults.standard.set(selectedID.uuidString, forKey: Self.selectionKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.selectionKey)
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(conversations)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            saveError = nil
        } catch {
            saveError = "Agent Chats could not be saved: \(error.localizedDescription)"
        }
    }
}
