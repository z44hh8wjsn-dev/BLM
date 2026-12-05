import Foundation

/// Searches the public Hugging Face model index. Only the search text, format filter and sort order are sent.
/// Results are summaries. Compatibility is judged from their metadata, and confirmed after download.
enum HubSearch {
    enum Format: String, CaseIterable, Identifiable {
        case any = "All"
        case mlx = "MLX"
        case gguf = "GGUF"

        var id: String { rawValue }

        /// The Hub library filter, or nil to search every model.
        var hubFilter: String? {
            switch self {
            case .any: return nil
            case .mlx: return "mlx"
            case .gguf: return "gguf"
            }
        }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case downloads
        case likes
        case recent

        var id: String { rawValue }

        var title: String {
            switch self {
            case .downloads: return "Downloads"
            case .likes: return "Likes"
            case .recent: return "Recently updated"
            }
        }

        var hubValue: String {
            switch self {
            case .downloads: return "downloads"
            case .likes: return "likes"
            case .recent: return "lastModified"
            }
        }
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

    /// The Hub reports `gated` as false, or as a string such as "auto" or "manual" when access needs approval.
    enum Gate: Decodable {
        case open
        case gated

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let flag = try? container.decode(Bool.self) {
                self = flag ? .gated : .open
            } else {
                self = .gated
            }
        }
    }

    struct Summary: Decodable {
        let id: String
        let downloads: Int?
        let likes: Int?
        let libraryName: String?
        let pipelineTag: String?
        let gated: Gate?
        let tags: [String]?
        let siblings: [Sibling]?

        struct Sibling: Decodable {
            let rfilename: String
            let size: Int64?
        }

        /// Total size of the weight files, when the index reports file sizes. Zero means unknown.
        var weightBytes: Int64 {
            (siblings ?? [])
                .filter { $0.rfilename.hasSuffix(".safetensors") || $0.rfilename.hasSuffix(".gguf") }
                .reduce(0) { $0 + ($1.size ?? 0) }
        }

        var isGGUF: Bool {
            (siblings ?? []).contains { $0.rfilename.lowercased().hasSuffix(".gguf") }
                || (tags ?? []).contains("gguf")
        }

        var isMLX: Bool {
            (libraryName ?? "") == "mlx" || (tags ?? []).contains("mlx")
        }
    }

    static func search(_ query: String, format: Format, sort: Sort, limit: Int = 40) async throws -> [Summary] {
        guard var components = URLComponents(string: "https://huggingface.co/api/models") else {
            throw Failure.invalidQuery
        }
        var items: [URLQueryItem] = []
        let needle = query.trimmingCharacters(in: .whitespaces)
        if !needle.isEmpty { items.append(URLQueryItem(name: "search", value: needle)) }
        if let filter = format.hubFilter { items.append(URLQueryItem(name: "filter", value: filter)) }
        items += [
            URLQueryItem(name: "sort", value: sort.hubValue),
            URLQueryItem(name: "direction", value: "-1"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "full", value: "true"),
            URLQueryItem(name: "blobs", value: "true")
        ]
        components.queryItems = items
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
        let format = summary.isGGUF ? "GGUF" : (summary.isMLX ? "MLX" : "Other")
        let downloads = summary.downloads.map { "\($0.formatted()) downloads on Hugging Face." } ?? "Found on Hugging Face."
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
            summary: downloads,
            modelType: "",
            isBuiltIn: false,
            supportsVision: false,
            sourceFormat: format,
            pipelineTag: summary.pipelineTag,
            gated: summary.gated.map { $0 == .gated })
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
