import Foundation
import MLXLMCommon

/// Turns stored messages into a model-ready transcript that stays within a character budget.
enum PromptBuilder {
    static func history(for messages: [ChatMessageRecord], system: String, characterBudget: Int) -> [Chat.Message] {
        var picked: [Chat.Message] = []
        var used = 0
        for message in messages.reversed() where message.errorText == nil {
            if message.role == .assistant && message.text.isEmpty { continue }
            let content = render(message)
            if used + content.count > characterBudget && !picked.isEmpty { break }
            used += content.count
            picked.append(message.role == .user ? .user(content) : .assistant(content))
        }
        var result: [Chat.Message] = []
        let instructions = system.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instructions.isEmpty { result.append(.system(instructions)) }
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
