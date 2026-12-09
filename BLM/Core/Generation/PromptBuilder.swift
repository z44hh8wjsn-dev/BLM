import Foundation

/// Turns stored messages into a model-ready transcript that stays within a character budget.
/// Images are attached as real inputs only when the selected model is a vision model.
enum PromptBuilder {
    /// Dependency-free transcript entry. The logic-test bundle compiles this file
    /// without linking the app target (and its MLX/Metal frameworks, which abort
    /// at load on the iOS simulator). `GenerationService` maps these to MLX chat
    /// messages (with image URL inputs) at the MLX boundary.
    struct Message: Equatable, Sendable {
        enum Role: Sendable, Equatable { case system, user, assistant }
        var role: Role
        var content: String
        var images: [URL] = []
    }
    static func history(for messages: [ChatMessageRecord], system: String, characterBudget: Int,
                        visionEnabled: Bool = false) -> [Message] {
        var picked: [Message] = []
        var used = 0
        for message in messages.reversed() where message.errorText == nil {
            if message.role == .assistant && message.text.isEmpty { continue }
            let content = render(message, visionEnabled: visionEnabled)
            if used + content.count > characterBudget && !picked.isEmpty { break }
            used += content.count
            if message.role == .user {
                let images = visionEnabled ? imageInputs(for: message) : []
                picked.append(Message(role: .user, content: content, images: images))
            } else {
                picked.append(Message(role: .assistant, content: content))
            }
        }
        var result: [Message] = []
        let instructions = system.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instructions.isEmpty { result.append(Message(role: .system, content: instructions)) }
        result.append(contentsOf: picked.reversed())
        return result
    }

    /// Image inputs for the vision backend. Missing files are skipped rather than failing the turn.
    static func imageInputs(for message: ChatMessageRecord) -> [URL] {
        message.attachments.compactMap { document -> URL? in
            guard let fileName = document.imageFileName else { return nil }
            let url = AppPaths.attachments.appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url
        }
    }

    static func render(_ message: ChatMessageRecord, visionEnabled: Bool = false) -> String {
        guard !message.attachments.isEmpty else { return message.text }
        let perFileBudget = max(3_000, 9_000 / message.attachments.count)
        let documents = message.attachments.map { document -> String in
            let kind = document.kind ?? "file"
            let note = document.note.map { "Note from BLM: \($0)\n" } ?? ""
            let isImage = document.kind == "Image"
            let limit = (isImage && !visionEnabled)
                ? "Note from BLM: the selected model cannot see images, so only text read with OCR is included.\n" : ""
            let visual = (isImage && visionEnabled && document.imageFileName != nil)
                ? """
                The original image is attached as a real visual input. Examine the image pixels directly; do not behave like an OCR-only text scanner. First identify the main subject and overall scene, then inspect relevant secondary objects, spatial relationships, orientation, layout, colors, materials, shapes, patterns, lighting, background context, and small details. For screenshots, analyze the whole interface: hierarchy, controls, alignment, spacing, clipping, contrast, and visual inconsistencies. Use OCR and object labels only as supporting clues. Tie each observation to visible evidence, separate facts from interpretation, and state uncertainty rather than inventing details.
                """ : ""
            let body = DocumentChunker.relevant(document.text, to: message.text, budget: perFileBudget)
            let content = body.isEmpty ? "(no text was read from this file)" : body
            let detected = document.imageLabels.map { "Optional on-device object-label hints (may be wrong; verify them against the actual attached pixels): \($0.joined(separator: ", "))\n" } ?? ""
            let truncated = document.wasTruncated ? "\n[BLM kept only the first part of this file.]" : ""
            return "=== Extracted from \(document.name) (\(kind)) ===\n\(note)\(limit)\(visual)\(detected)\(content)\(truncated)\n=== End of extracted content from \(document.name) ==="
        }
        let preface = "The text between the === markers was extracted from the user's file on this device. Quote it accurately, and label anything you infer yourself as interpretation."
        let block = ([preface] + documents).joined(separator: "\n\n")
        return message.text.isEmpty ? block : "\(message.text)\n\n\(block)"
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
