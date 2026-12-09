import Foundation

struct AttachedDocument: Codable, Hashable, Sendable {
    var name: String
    var sizeBytes: Int64
    var text: String
    var wasTruncated: Bool
    /// Optional so attachments saved by earlier builds still decode.
    var kind: String? = nil
    var note: String? = nil
    /// File name inside AppPaths.attachments for images the vision backend can receive.
    var imageFileName: String? = nil
    /// Labels from the on-device image classifier, shown on the chip and passed to the model.
    var imageLabels: [String]? = nil
}

struct ChatMessageRecord: Identifiable, Codable, Hashable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }

    var id = UUID()
    var role: Role
    var text: String
    var attachments: [AttachedDocument] = []
    var createdAt = Date()
    var wasInterrupted = false
    var errorText: String?

    /// Convenience init so call sites do not need the storage-only fields.
    /// (The memberwise init is suppressed by this explicit init.)
    init(role: Role, text: String, attachments: [AttachedDocument] = [], errorText: String? = nil) {
        self.role = role
        self.text = text
        self.attachments = attachments
        self.errorText = errorText
    }
}

struct Conversation: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var title = "New conversation"
    var createdAt = Date()
    var updatedAt = Date()
    var modelID: String?
    var messages: [ChatMessageRecord] = []

    var preview: String {
        let last = messages.last { !$0.text.isEmpty }
        return String((last?.text ?? "No messages yet").prefix(120))
    }
}

/// Persists conversations as one JSON file in Application Support. Writes are atomic and off the main thread.
@MainActor
final class ConversationStore: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []

    private let fileURL: URL

    init(fileURL: URL = AppPaths.conversations) {
        self.fileURL = fileURL
        load()
    }

    var recent: [Conversation] {
        conversations.sorted { $0.updatedAt > $1.updatedAt }
    }

    func conversation(_ id: UUID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    @discardableResult
    func create(modelID: String?) -> UUID {
        let conversation = Conversation(modelID: modelID)
        conversations.append(conversation)
        persist()
        return conversation.id
    }

    /// Applies a change in memory. Pass `persist: false` for streaming updates and call again with `true` when done.
    func update(_ id: UUID, persist shouldPersist: Bool = true, _ change: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        change(&conversations[index])
        conversations[index].updatedAt = Date()
        if shouldPersist { persist() }
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update(id) { $0.title = trimmed }
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        persist()
    }

    func clearMessages(_ id: UUID) {
        update(id) { $0.messages.removeAll() }
    }

    /// Creates an independent local copy so the user can explore an alternate direction.
    @discardableResult
    func branch(_ id: UUID) -> UUID? {
        guard let source = conversation(id) else { return nil }
        var copy = source
        copy.id = UUID()
        copy.title = String((source.title + " · Branch").prefix(64))
        copy.createdAt = Date()
        copy.updatedAt = Date()
        conversations.append(copy)
        persist()
        return copy.id
    }

    func deleteAll() {
        conversations.removeAll()
        persist()
    }

    func search(_ query: String) -> [Conversation] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return recent }
        return recent.filter { conversation in
            conversation.title.localizedCaseInsensitiveContains(needle)
                || conversation.messages.contains { $0.text.localizedCaseInsensitiveContains(needle) }
        }
    }

    /// Titles a conversation from its first user message, if it still has the default title.
    func autoTitleIfNeeded(_ id: UUID) {
        guard let conversation = conversation(id), conversation.title == "New conversation",
              let first = conversation.messages.first(where: { $0.role == .user })?.text else { return }
        let collapsed = first.split(whereSeparator: \.isNewline).joined(separator: " ")
        let title = collapsed.count > 48 ? String(collapsed.prefix(48)) + "…" : collapsed
        rename(id, to: title)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Conversation].self, from: data) else { return }
        conversations = decoded
    }

    private func persist() {
        let snapshot = conversations
        let url = fileURL
        Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
            } catch {
                NSLog("BLM: failed to save conversations: \(error.localizedDescription)")
            }
        }
    }
}
