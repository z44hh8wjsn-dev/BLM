import Foundation

/// Splits extracted text into sections that keep their location markers ([Page 3], [Rows 1–50]),
/// and selects the sections most relevant to a question so long files fit the model's context.
enum DocumentChunker {
    struct Chunk {
        let index: Int
        let label: String?
        let text: String
    }

    static let targetCharacters = 1_800

    private static let stopWords: Set<String> = [
        "the", "and", "for", "are", "but", "not", "you", "all", "any", "can", "this", "that", "with",
        "from", "about", "what", "which", "who", "how", "why", "when", "where", "does", "have", "has",
        "file", "document", "please", "tell", "give", "show", "into", "your", "there", "their"
    ]

    static func chunks(of text: String) -> [Chunk] {
        var chunks: [Chunk] = []
        var label: String?
        var buffer = ""

        func flush() {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                chunks.append(Chunk(index: chunks.count, label: label, text: trimmed))
            }
            buffer = ""
        }

        for paragraph in text.components(separatedBy: "\n\n") {
            var body = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            if body.hasPrefix("["), let newline = body.firstIndex(of: "\n") {
                let first = String(body[..<newline])
                if first.hasSuffix("]") {
                    flush()
                    label = first
                    body = String(body[body.index(after: newline)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            for piece in split(body) {
                if buffer.count + piece.count > targetCharacters { flush() }
                buffer += buffer.isEmpty ? piece : "\n\n" + piece
            }
        }
        flush()
        return chunks
    }

    /// Returns the whole text when it fits the budget. Otherwise returns the best-matching sections in document order.
    static func relevant(_ text: String, to question: String, budget: Int) -> String {
        let all = chunks(of: text)
        guard !all.isEmpty else { return "" }
        let total = all.reduce(0) { $0 + $1.text.count }
        if total <= budget { return render(all, omitted: 0) }

        let terms = queryTerms(question)
        let scored: [(Chunk, Int)] = all.map { chunk in
            let lower = chunk.text.lowercased()
            let hits = terms.reduce(0) { $0 + lower.components(separatedBy: $1).count - 1 }
            return (chunk, hits + (chunk.index == 0 ? 1 : 0))
        }

        var picked = Set<Int>()
        var used = 0
        let ranked = scored.sorted { lhs, rhs in
            lhs.1 != rhs.1 ? lhs.1 > rhs.1 : lhs.0.index < rhs.0.index
        }
        for (chunk, _) in ranked {
            let cost = chunk.text.count + 40
            guard used + cost <= budget else { continue }
            picked.insert(chunk.index)
            used += cost
        }
        let selected = all.filter { picked.contains($0.index) }
        return render(selected, omitted: all.count - selected.count)
    }

    static func queryTerms(_ question: String) -> [String] {
        let words = question.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        return Array(Set(words.filter { $0.count >= 3 && !stopWords.contains($0) }))
    }

    static func render(_ chunks: [Chunk], omitted: Int) -> String {
        var parts = chunks.map { chunk -> String in
            let heading = chunk.label ?? "[Section \(chunk.index + 1)]"
            return "\(heading)\n\(chunk.text)"
        }
        if omitted > 0 {
            parts.append("[\(omitted) other sections were left out to fit the model’s context. Ask about a specific part to bring it in.]")
        }
        return parts.joined(separator: "\n\n")
    }

    /// Splits one oversized paragraph at line breaks so no piece is far larger than the target.
    private static func split(_ text: String) -> [String] {
        guard text.count > targetCharacters * 2 else { return text.isEmpty ? [] : [text] }
        var pieces: [String] = []
        var remaining = Substring(text)
        while remaining.count > targetCharacters {
            let cut = remaining.index(remaining.startIndex, offsetBy: targetCharacters)
            let breakAt = remaining[..<cut].lastIndex(of: "\n") ?? cut
            pieces.append(String(remaining[..<breakAt]))
            remaining = remaining[breakAt...].drop(while: { $0 == "\n" })
        }
        if !remaining.isEmpty { pieces.append(String(remaining)) }
        return pieces
    }
}
