import Foundation
import PDFKit

/// Extracts text from attachments so the model is given the real document content.
/// Scanned PDFs without a text layer are rejected rather than sent empty.
enum DocumentExtractor {
    static let maxCharacters = 12_000
    static let supportedExtensions = ["pdf", "txt", "md", "markdown"]

    enum Failure: LocalizedError {
        case unsupportedType(String)
        case unreadable(String)
        case noText(String)

        var errorDescription: String? {
            switch self {
            case .unsupportedType(let ext):
                return "“.\(ext)” files are not supported. Use PDF, TXT, or Markdown."
            case .unreadable(let name):
                return "“\(name)” could not be read."
            case .noText(let name):
                return "“\(name)” has no selectable text. Scanned pages need OCR, which BLM does not include yet."
            }
        }
    }

    static func extract(from url: URL) throws -> AttachedDocument {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)

        let text: String
        switch ext {
        case "pdf":
            guard let document = PDFDocument(url: url) else { throw Failure.unreadable(name) }
            text = (0..<document.pageCount)
                .compactMap { document.page(at: $0)?.string }
                .joined(separator: "\n\n")
        case "txt", "md", "markdown":
            guard let content = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
                throw Failure.unreadable(name)
            }
            text = content
        default:
            throw Failure.unsupportedType(ext)
        }

        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw Failure.noText(name) }
        return AttachedDocument(
            name: name,
            sizeBytes: size,
            text: String(cleaned.prefix(maxCharacters)),
            wasTruncated: cleaned.count > maxCharacters)
    }
}
