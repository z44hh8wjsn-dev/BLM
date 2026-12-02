import Foundation

/// Turns stored messages into a model-ready transcript that stays within a character budget.
///
/// Uses the local `Message` type instead of MLX's `Chat.Message` so this file stays
/// dependency-free: the logic-test bundle compiles it without linking the app target
/// (and its MLX/Metal frameworks, which abort at load on the iOS simulator).
/// `GenerationService` maps these to `Chat.Message` at the MLX boundary.
enum PromptBuilder {
    struct Message: Equatable, Sendable {
        enum Role: Sendable, Equatable { case system, user, assistant }
        var role: Role
        var content: String
    }

    static func history(for messages: [ChatMessageRecord], system: String, characterBudget: Int) -> [Message] {
        var picked: [Message] = []
        var used = 0
        for message in messages.reversed() where message.errorText == nil {
            if message.role == .assistant && message.text.isEmpty { continue }
            let content = render(message)
            if used + content.count > characterBudget && !picked.isEmpty { break }
            used += content.count
            picked.append(Message(role: message.role == .user ? .user : .assistant, content: content))
        }
        var result: [Message] = []
        let instructions = system.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instructions.isEmpty { result.append(Message(role: .system, content: instructions)) }
        result.append(contentsOf: picked.reversed())
        return result
    }

    static func render(_ message: ChatMessageRecord) -> String {
        guard !message.attachments.isEmpty else { return message.text }
        let documents = message.attachments.map { document in
            let note = document.wasTruncated ? " (truncated to the first part)" : ""
            return "---\nAttached document: \(document.name)\(note)\n\(document.text)\n---"
        }.joined(separator: "\n")
        return message.text.isEmpty ? documents : "\(message.text)\n\n\(documents)"
    }
}

/// Qwen3-style models emit <think>…</think> reasoning. Hide it from the reply while it streams.
enum ThinkingFilter {
    struct Result {
        let visible: String
        let isThinking: Bool
    }

    static func process(_ raw: String) -> Result {
        var text = raw
        var isThinking = false
        while let open = text.range(of: "<think>") {
            if let close = text.range(of: "</think>", range: open.upperBound..<text.endIndex) {
                text.removeSubrange(open.lowerBound..<close.upperBound)
            } else {
                text.removeSubrange(open.lowerBound..<text.endIndex)
                isThinking = true
                break
            }
        }
        return Result(visible: text.trimmingCharacters(in: .whitespacesAndNewlines), isThinking: isThinking)
    }
}
