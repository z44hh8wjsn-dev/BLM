import Foundation

/// A generated HTML document that can be saved as a real .html file.
struct AgentHTMLArtifact: Equatable {
    let title: String
    let html: String
}

/// Finds complete HTML documents in model output and keeps Builder source attached to the final reply.
enum AgentArtifactParser {
    static func htmlArtifact(in source: String) -> AgentHTMLArtifact? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let fencedPatterns = [
            #"(?is)```(?:html|htm)\s*\r?\n(.*?)```"#,
            #"(?is)```\s*\r?\n(.*?)```"#
        ]

        for pattern in fencedPatterns {
            guard let candidate = firstCapture(pattern, in: trimmed) else { continue }
            if let artifact = makeArtifact(candidate) { return artifact }
        }

        return makeArtifact(trimmed)
    }

    /// The Leader can accidentally summarize or omit a Builder's source. For HTML requests,
    /// preserve the Builder's complete document in the saved assistant reply as a fenced block.
    static func preserveHTMLArtifact(reply: String?, request: String, builderOutputs: [String]) -> String? {
        let visibleReply = reply?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard requestsHTMLFile(request) else { return visibleReply.isEmpty ? nil : visibleReply }
        guard htmlArtifact(in: visibleReply) == nil,
              let artifact = builderOutputs.lazy.compactMap(htmlArtifact(in:)).first else {
            return visibleReply.isEmpty ? nil : visibleReply
        }

        let intro = visibleReply.isEmpty ? "Your HTML file is ready." : visibleReply
        return intro + "\n\n```html\n" + artifact.html + "\n```"
    }

    private static func requestsHTMLFile(_ request: String) -> Bool {
        let text = request.lowercased()
        return text.contains("html") || text.contains(".htm") || text.contains("web page") ||
            text.contains("website") || text.contains("browser game")
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func makeArtifact(_ candidate: String) -> AgentHTMLArtifact? {
        let lowered = candidate.lowercased()
        guard lowered.contains("<html") || lowered.contains("<!doctype html") else { return nil }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let documentStart = trimmed.range(of: "<!doctype html", options: .caseInsensitive)?.lowerBound
            ?? trimmed.range(of: "<html", options: .caseInsensitive)?.lowerBound
        guard let documentStart else { return nil }
        var document = String(trimmed[documentStart...])
        if let closingTag = document.range(of: "</html>", options: [.caseInsensitive, .backwards]) {
            document = String(document[..<closingTag.upperBound])
        }

        let titlePattern = #"(?is)<title[^>]*>(.*?)</title>"#
        let rawTitle = firstCapture(titlePattern, in: document)
        let title = rawTitle?.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = title.flatMap { $0.isEmpty ? nil : $0 } ?? "BLM HTML project"
        return AgentHTMLArtifact(title: displayTitle, html: document)
    }
}
