import Foundation

enum WebSearchService {
    struct Result: Sendable {
        let title: String
        let url: String
        let snippet: String
    }

    enum SearchError: LocalizedError {
        case invalidQuery
        case requestFailed
        case noResults

        var errorDescription: String? {
            switch self {
            case .invalidQuery: return "Enter a search term after /web."
            case .requestFailed: return "The search provider did not return a usable response."
            case .noResults: return "No readable web results were found. Try a different search phrase."
            }
        }
    }

    static func query(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        for command in ["/web", "@web"] {
            if lower == command { return "" }
            if lower.hasPrefix(command + " ") {
                return String(trimmed.dropFirst(command.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    static func search(query: String) async throws -> [Result] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw SearchError.invalidQuery }

        var components = URLComponents(string: "https://html.duckduckgo.com/html/")
        components?.queryItems = [URLQueryItem(name: "q", value: cleaned)]
        guard let url = components?.url else { throw SearchError.invalidQuery }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("Mozilla/5.0 (iPad; BLM)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw SearchError.requestFailed
        }

        let html = String(decoding: data, as: UTF8.self)
        let anchors = try matches(#"(?is)<a\b[^>]*class=["'][^"']*result__a[^"']*["'][^>]*>.*?</a>"#, in: html)
        let snippetMatches = try matches(#"(?is)<(?:a|div)\b[^>]*class=["'][^"']*result__snippet[^"']*["'][^>]*>(.*?)</(?:a|div)>"#, in: html)
        let snippets = snippetMatches.compactMap { capture(1, from: $0, in: html) }.map(stripHTML)

        var results: [Result] = []
        for match in anchors {
            guard let range = Range(match.range, in: html) else { continue }
            let tag = String(html[range])
            guard let hrefMatch = try firstMatch(#"(?is)href=["']([^"']+)["']"#, in: tag),
                  let href = capture(1, from: hrefMatch, in: tag),
                  let resolvedURL = resolveResultURL(href) else { continue }
            let title = stripHTML(tag)
            guard !title.isEmpty, !results.contains(where: { $0.url == resolvedURL }) else { continue }
            let index = results.count
            let snippet = index < snippets.count ? snippets[index] : "Open the source to read the page."
            results.append(Result(title: title, url: resolvedURL, snippet: snippet))
            if results.count == 5 { break }
        }
        guard !results.isEmpty else { throw SearchError.noResults }
        return results
    }

    private static func matches(_ pattern: String, in text: String) throws -> [NSTextCheckingResult] {
        let regex = try NSRegularExpression(pattern: pattern, options: [])
        return regex.matches(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text))
    }

    private static func firstMatch(_ pattern: String, in text: String) throws -> NSTextCheckingResult? {
        try matches(pattern, in: text).first
    }

    private static func capture(_ index: Int, from match: NSTextCheckingResult, in text: String) -> String? {
        guard index < match.numberOfRanges,
              let range = Range(match.range(at: index), in: text) else { return nil }
        return String(text[range])
    }

    private static func stripHTML(_ value: String) -> String {
        let plain = value.replacingOccurrences(of: #"(?is)<[^>]+>"#, with: " ", options: .regularExpression)
        return decodeEntities(plain)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private static func resolveResultURL(_ href: String) -> String? {
        let candidate: String
        if href.hasPrefix("//") {
            candidate = "https:" + href
        } else if href.hasPrefix("/") {
            candidate = "https://duckduckgo.com" + href
        } else {
            candidate = href
        }
        guard let components = URLComponents(string: candidate) else { return nil }
        if let redirected = components.queryItems?.first(where: { $0.name == "uddg" })?.value,
           let url = URL(string: redirected),
           ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
            return url.absoluteString
        }
        guard let url = URL(string: candidate),
              ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        guard !(url.host?.lowercased().contains("duckduckgo.com") ?? true) else { return nil }
        return url.absoluteString
    }
}
