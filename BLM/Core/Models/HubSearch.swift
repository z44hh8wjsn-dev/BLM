import Foundation

/// Searches the public Hugging Face model index. Only the search text and the format filter are sent.
/// Results are summaries. A result is only checked for compatibility after its files are downloaded.
enum HubSearch {
    enum Format: String, CaseIterable, Identifiable {
        case mlx = "MLX"
        case gguf = "GGUF"

        var id: String { rawValue }
        var hubFilter: String { rawValue.lowercased() }
    }

    enum Failure: LocalizedError {
        case badResponse(Int)
        case invalidQuery

        var errorDescription: String? {
            switch self {
            case .badResponse(let code):
                return "Hugging Face returned status \(code). Try again in a moment."
            case .invalidQuery:
                return "The search could not be sent. Try a simpler query."
            }
        }
    }

    struct Summary: Decodable {
        let id: String
        let downloads: Int?
        let likes: Int?
        let libraryName: String?
        let tags: [String]?
        let siblings: [Sibling]?

        struct Sibling: Decodable {
            let rfilename: String
            let size: Int64?
        }

        /// Total size of the weight files, when the index reports file sizes. Zero means unknown.
        var bestGGUFFile: Sibling? {
            let files = (siblings ?? []).filter {
                let name = $0.rfilename.lowercased()
                return name.hasSuffix(".gguf")
                    && !name.contains("mmproj")
                    && name.range(of: #"[-_]\d{5}-of-\d{5}\.gguf$"#, options: .regularExpression) == nil
            }
            let preferred = ["q4_k_m", "q4_k_s", "q4_0", "q5_k_m", "q5_k_s", "q3_k_m", "q3_k_s", "q2_k"]
            return files.sorted { lhs, rhs in
                let l = lhs.rfilename.lowercased()
                let r = rhs.rfilename.lowercased()
                let li = preferred.firstIndex(where: { l.contains($0) }) ?? preferred.count
                let ri = preferred.firstIndex(where: { r.contains($0) }) ?? preferred.count
                if li != ri { return li < ri }
                return (lhs.size ?? Int64.max) < (rhs.size ?? Int64.max)
            }.first
        }

        var weightBytes: Int64 {
            if isGGUF { return bestGGUFFile?.size ?? 0 }
            return (siblings ?? [])
                .filter { $0.rfilename.hasSuffix(".safetensors") }
                .reduce(0) { $0 + ($1.size ?? 0) }
        }

        var isGGUF: Bool {
            (siblings ?? []).contains { $0.rfilename.lowercased().hasSuffix(".gguf") }
                || (tags ?? []).contains("gguf")
        }
    }

    static func search(_ query: String, format: Format, limit: Int = 30) async throws -> [Summary] {
        guard var components = URLComponents(string: "https://huggingface.co/api/models") else {
            throw Failure.invalidQuery
        }
        components.queryItems = [
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "filter", value: format.hubFilter),
            URLQueryItem(name: "sort", value: "downloads"),
            URLQueryItem(name: "direction", value: "-1"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "full", value: "true"),
            URLQueryItem(name: "blobs", value: "true")
        ]
        guard let url = components.url else { throw Failure.invalidQuery }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.badResponse(0) }
        guard (200..<300).contains(http.statusCode) else { throw Failure.badResponse(http.statusCode) }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode([Summary].self, from: data)
    }
}

extension ModelDefinition {
    /// Builds an entry from a search result. The id is filesystem-safe and stable across searches.
    static func fromHub(_ summary: HubSearch.Summary) -> ModelDefinition {
        let parts = summary.id.split(separator: "/", maxSplits: 1).map(String.init)
        let owner = parts.count == 2 ? parts[0] : "Hugging Face"
        let name = parts.last ?? summary.id
        let format = summary.isGGUF ? "GGUF" : "MLX"
        let downloads = summary.downloads.map { "\($0.formatted()) downloads on Hugging Face." } ?? "Found on Hugging Face."
        let detail: String
        if format == "GGUF", let filename = summary.bestGGUFFile?.rfilename {
            detail = "Selected file: \(filename). Runs locally with llama.cpp."
        } else {
            detail = "Compatibility is checked after download."
        }
        return ModelDefinition(
            id: "hub-" + summary.id.replacingOccurrences(of: "/", with: "--"),
            name: name.replacingOccurrences(of: "-", with: " "),
            publisher: owner,
            repo: summary.id,
            parameterCount: parameterLabel(in: name),
            quantization: quantizationLabel(in: name),
            downloadSizeGB: Double(summary.weightBytes) / 1_000_000_000,
            contextLength: 0,
            licenseName: "See the model page",
            licenseURL: "https://huggingface.co/\(summary.id)",
            summary: downloads + " " + detail,
            modelType: "",
            isBuiltIn: false,
            supportsVision: false,
            sourceFormat: format,
            artifactFilename: summary.bestGGUFFile?.rfilename)
    }

    static func parameterLabel(in name: String) -> String {
        firstMatch(#"(?<![\d.])\d+(?:\.\d+)?B(?![a-z])"#, in: name)?.uppercased() ?? "Unknown"
    }

    static func quantizationLabel(in name: String) -> String {
        guard let raw = firstMatch(#"(?<![a-z0-9])(?:\d+bit|bf16|fp16|q\d(?:_[a-z0-9]+)*)(?![a-z0-9])"#, in: name)?.lowercased() else {
            return "Unknown"
        }
        if raw.hasSuffix("bit") { return raw.replacingOccurrences(of: "bit", with: "-bit") }
        return raw.uppercased()
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return String(text[range])
    }
}
