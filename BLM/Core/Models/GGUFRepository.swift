import Foundation

/// One GGUF file in a Hugging Face repository.
struct GGUFFile: Identifiable, Hashable, Sendable {
    let name: String
    let sizeBytes: Int64
    let quantization: String
    /// Vision projector (mmproj). Needed next to a vision-language model for image input.
    let isProjector: Bool

    var id: String { name }
}

/// Lists GGUF files in a Hugging Face repository, and builds download addresses for them.
enum GGUFRepository {
    enum Failure: LocalizedError {
        case badResponse(Int)
        case noGGUFFiles(String)

        var errorDescription: String? {
            switch self {
            case .badResponse(let code):
                return "Hugging Face returned status \(code) for this repository."
            case .noGGUFFiles(let repo):
                return "\(repo) has no GGUF files."
            }
        }
    }

    private struct RepoInfo: Decodable {
        let siblings: [Sibling]?

        struct Sibling: Decodable {
            let rfilename: String
            let size: Int64?
        }
    }

    /// The GGUF files in a repository, smallest first, with vision projectors listed last.
    static func files(in repo: String) async throws -> [GGUFFile] {
        guard let url = URL(string: "https://huggingface.co/api/models/\(repo)?blobs=true") else {
            throw Failure.noGGUFFiles(repo)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Failure.badResponse(status) }

        let info = try JSONDecoder().decode(RepoInfo.self, from: data)
        let files = (info.siblings ?? [])
            .filter { $0.rfilename.lowercased().hasSuffix(".gguf") }
            .map { sibling in
                GGUFFile(name: sibling.rfilename,
                         sizeBytes: sibling.size ?? 0,
                         quantization: quantization(for: sibling.rfilename),
                         isProjector: isProjector(sibling.rfilename))
            }
            .sorted { lhs, rhs in
                lhs.isProjector != rhs.isProjector ? !lhs.isProjector : lhs.sizeBytes < rhs.sizeBytes
            }
        guard !files.isEmpty else { throw Failure.noGGUFFiles(repo) }
        return files
    }

    static func downloadURL(repo: String, file: String) -> URL? {
        guard let encoded = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://huggingface.co/\(repo)/resolve/main/\(encoded)")
    }

    static func isProjector(_ name: String) -> Bool {
        name.lowercased().contains("mmproj")
    }

    /// The quantization named in a file name, such as Q4_K_M or IQ3_XS. Returns "Unknown" when none is named.
    static func quantization(for name: String) -> String {
        let pattern = #"(?i)(IQ\d_[A-Z0-9_]+|Q\d(?:_[A-Z0-9]+)*|BF16|F16|F32)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let range = Range(match.range, in: name) else { return "Unknown" }
        return String(name[range]).uppercased()
    }
}

extension ModelDefinition {
    /// A library entry for one GGUF file. Its id is filesystem-safe, and it persists between launches once installed.
    static func ggufEntry(repo: String, file: GGUFFile, projector: GGUFFile? = nil) -> ModelDefinition {
        let owner = repo.split(separator: "/", maxSplits: 1).first.map(String.init) ?? "Hugging Face"
        let repoName = repo.split(separator: "/", maxSplits: 1).last.map(String.init) ?? repo
        let stem = (file.name as NSString).deletingPathExtension
        let id = "hub-gguf-" + repo.replacingOccurrences(of: "/", with: "--")
            + "--" + stem.replacingOccurrences(of: "/", with: "--")
        return ModelDefinition(
            id: id,
            name: repoName.replacingOccurrences(of: "-", with: " ") + " · " + file.quantization,
            publisher: owner,
            repo: repo,
            parameterCount: parameterLabel(in: repoName),
            quantization: file.quantization,
            downloadSizeGB: Double(file.sizeBytes) / 1_000_000_000,
            contextLength: 0,
            licenseName: "See the model page",
            licenseURL: "https://huggingface.co/\(repo)",
            summary: file.isProjector ? "Vision projector for a GGUF vision-language model." : "GGUF file \(file.name).",
            modelType: "",
            isBuiltIn: false,
            supportsVision: projector != nil,
            sourceFormat: "GGUF",
            pipelineTag: nil,
            gated: nil,
            ggufFileName: file.name,
            ggufProjectorFileName: projector?.name)
    }
}
