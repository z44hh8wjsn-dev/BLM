import AVFoundation
import Foundation
import ImageIO
import PDFKit
import Speech
import UIKit
import UniformTypeIdentifiers
import Vision
import ZIPFoundation

/// Reads attachments on this iPad. Nothing is uploaded. PDFKit, Vision (OCR), Speech (on-device
/// transcription), ImageIO and Foundation parse each file locally. A file either yields text with
/// location markers, or fails with a specific reason. It is never sent as empty text.
enum DocumentExtractor {
    static let maxFileBytes: Int64 = 40 * 1024 * 1024
    static let maxCSVBytes = 5 * 1024 * 1024
    static let maxStoredCharacters = 300_000
    static let maxOCRPages = 40
    static let maxSpreadsheetRows = 20_000
    static let maxAudioSeconds: Double = 600

    static let textExtensions: Set<String> = [
        "txt", "log", "md", "markdown", "json", "xml", "yaml", "yml", "toml", "ini", "csv", "sql",
        "swift", "py", "js", "ts", "jsx", "tsx", "css", "java", "kt", "c", "h", "cpp", "hpp",
        "go", "rs", "rb", "sh", "tex"
    ]
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "webp", "gif"]
    static let audioExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "flac"]
    static let officeExtensions: Set<String> = ["docx", "xlsx", "pptx"]
    static let ebookExtensions: Set<String> = ["epub"]
    static let richExtensions: Set<String> = ["rtf", "html", "htm"]
    static let unsupportedExtensions: Set<String> = ["doc", "xls", "ppt"]
    static let maxOfficeExpandedBytes = 48 * 1024 * 1024

    /// File types offered by the Files picker. Unsupported ones are listed so the user gets a clear reason.
    static var importTypes: [UTType] {
        var types: [UTType] = [.item, .pdf, .plainText, .rtf, .html, .commaSeparatedText, .json, .xml, .image, .audio]
        let extensions = textExtensions.union(imageExtensions).union(audioExtensions)
            .union(officeExtensions).union(ebookExtensions).union(richExtensions).union(unsupportedExtensions).sorted()
        for ext in extensions {
            if let type = UTType(filenameExtension: ext), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    struct Extraction {
        let kind: String
        let text: String
        let note: String?
        var imageFileName: String? = nil
        var imageLabels: [String]? = nil
    }

    enum Failure: LocalizedError {
        case tooLarge(String)
        case unsupported(String, String)
        case unreadable(String)
        case binary(String)
        case locked(String)
        case noText(String, String)
        case tooLong(String)
        case speechPermission
        case onDeviceUnavailable

        var errorDescription: String? {
            switch self {
            case .tooLarge(let name):
                return "\(name) is larger than \(ByteCountFormatter.string(fromByteCount: DocumentExtractor.maxFileBytes, countStyle: .file)). Attach a smaller part of it."
            case .unsupported(let name, let reason):
                return "\(name) can’t be read yet. \(reason)"
            case .unreadable(let name):
                return "\(name) could not be opened or parsed."
            case .binary(let name):
                return "\(name) looks like a binary file, so BLM has no text to read from it."
            case .locked(let name):
                return "\(name) is password protected. Unlock it in Files, then attach it again."
            case .noText(let name, let reason):
                return "No readable text was found in \(name). \(reason)"
            case .tooLong(let name):
                return "\(name) is longer than 10 minutes. Attach a shorter recording."
            case .speechPermission:
                return "Speech recognition is off. Enable it in Settings › BLM to transcribe audio."
            case .onDeviceUnavailable:
                return "This language can’t be transcribed on the device, so BLM won’t send the audio to Apple."
            }
        }
    }

    /// Runs off the main thread. `progress` reports short status text such as "Reading page 3 of 20".
    static func extract(from url: URL,
                        progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> AttachedDocument {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard size <= DocumentExtractor.maxFileBytes else { throw Failure.tooLarge(name) }

        let result: Extraction
        if ext == "pdf" {
            result = try extractPDF(url, name: name, progress: progress)
        } else if ebookExtensions.contains(ext) {
            result = try extractEPUB(url, name: name)
        } else if officeExtensions.contains(ext) {
            result = try extractOffice(url, name: name, ext: ext)
        } else if richExtensions.contains(ext) {
            result = try extractRich(url, name: name, ext: ext)
        } else if ext == "csv" {
            result = try extractCSV(url, name: name)
        } else if imageExtensions.contains(ext) {
            result = try extractImage(url, name: name)
        } else if audioExtensions.contains(ext) {
            result = try await transcribe(url, name: name, progress: progress)
        } else if textExtensions.contains(ext) {
            result = try extractText(url, name: name, ext: ext)
        } else if unsupportedExtensions.contains(ext) {
            throw Failure.unsupported(name, unsupportedReason(for: ext))
        } else {
            result = try extractUnknownText(url, name: name, ext: ext)
        }

        let cleaned = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Images are kept even without OCR text, because a vision model can read them directly.
        guard !cleaned.isEmpty || result.imageFileName != nil else {
            throw Failure.noText(name, result.note ?? "The file is empty.")
        }
        return AttachedDocument(
            name: name,
            sizeBytes: size,
            text: String(cleaned.prefix(maxStoredCharacters)),
            wasTruncated: cleaned.count > maxStoredCharacters,
            kind: result.kind,
            note: result.note,
            imageFileName: result.imageFileName,
            imageLabels: result.imageLabels)
    }

    /// The SF Symbol used for an attachment of a given kind.
    static func symbol(for kind: String?) -> String {
        switch kind {
        case "PDF": return "doc.richtext"
        case "Image": return "photo"
        case "Audio": return "waveform"
        case "Spreadsheet": return "tablecells"
        case "Source code": return "chevron.left.forwardslash.chevron.right"
        case "Data": return "curlybraces"
        case "Markdown", "Text", "Rich text", "Word", "Web page": return "doc.text"
        default: return "doc"
        }
    }

    // MARK: - Formats

    private static func unsupportedReason(for ext: String) -> String {
        switch ext {
        case "doc":
            return "Legacy .doc files are not supported. Save the document as .docx or PDF, then attach it."
        case "xls":
            return "Legacy .xls files are not supported. Save the workbook as .xlsx or CSV, then attach it."
        default:
            return "Legacy .ppt files are not supported. Save the presentation as .pptx or PDF, then attach it."
        }
    }

    /// Best-effort fallback for unrecognised extensions. It accepts only files that
    /// look like ordinary text; binary data is rejected rather than fed to the model as
    /// corrupted text or described as successfully decoded.
    private static func extractUnknownText(_ url: URL, name: String, ext: String) throws -> Extraction {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard let text = decodeUnknownText(data), !text.isEmpty else {
            throw Failure.unsupported(
                name,
                "This extension has no dedicated BLM parser and the contents do not look like readable text. Convert it to PDF, DOCX, XLSX, PPTX, CSV, or a supported media format."
            )
        }
        return Extraction(
            kind: "Text",
            text: text,
            note: "The .\(ext.isEmpty ? "unknown" : ext) extension has no dedicated parser. BLM recognised the file contents as plain text; it did not execute the file or interpret a proprietary binary format."
        )
    }

    /// Strict-enough text detection for unknown extensions, exposed internally for unit tests.
    static func decodeUnknownText(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        let decoded: String?
        if data.starts(with: [0xFF, 0xFE]) {
            decoded = String(data: Data(data.dropFirst(2)), encoding: .utf16LittleEndian)
        } else if data.starts(with: [0xFE, 0xFF]) {
            decoded = String(data: Data(data.dropFirst(2)), encoding: .utf16BigEndian)
        } else if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            decoded = String(data: Data(data.dropFirst(3)), encoding: .utf8)
        } else {
            decoded = String(data: data, encoding: .utf8)
        }
        guard let text = decoded?.trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        ), !text.isEmpty else { return nil }

        let scalars = Array(text.unicodeScalars)
        let controlCount = scalars.filter {
            CharacterSet.controlCharacters.contains($0) &&
            !CharacterSet.whitespacesAndNewlines.contains($0)
        }.count
        let ratio = Double(controlCount) / Double(max(1, scalars.count))
        guard ratio <= 0.015 else { return nil }
        return text
    }

    private static func extractPDF(_ url: URL, name: String,
                                   progress: @escaping @Sendable (String) -> Void) throws -> Extraction {
        guard let document = PDFDocument(url: url) else { throw Failure.unreadable(name) }
        if document.isLocked { throw Failure.locked(name) }
        let total = document.pageCount
        guard total > 0 else { throw Failure.unreadable(name) }

        var pages = [String](repeating: "", count: total)
        var needsOCR: [Int] = []
        for index in 0..<total {
            let text = document.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.isEmpty { needsOCR.append(index) } else { pages[index] = text }
        }

        var notes: [String] = []
        let ocrPages = Array(needsOCR.prefix(maxOCRPages))
        if needsOCR.count > ocrPages.count {
            notes.append("OCR was applied to the first \(maxOCRPages) pages without text only.")
        }
        var ocrFoundText = false
        for index in ocrPages {
            progress("Reading page \(index + 1) of \(total) with OCR")
            pages[index] = autoreleasepool { () -> String in
                guard let page = document.page(at: index), let image = renderPage(page) else { return "" }
                return (try? recognizeText(in: image)) ?? ""
            }
            if !pages[index].isEmpty { ocrFoundText = true }
        }
        if ocrFoundText {
            notes.append("Pages marked as OCR were read from scanned images on this iPad. OCR can misread characters.")
        }

        var parts: [String] = []
        if let title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, !title.isEmpty {
            parts.append("Title: \(title)")
        }
        for (index, text) in pages.enumerated() where !text.isEmpty {
            parts.append("[Page \(index + 1)]\n\(text)")
        }
        if parts.isEmpty {
            notes.append("The pages have no text layer, and OCR found no text.")
        }
        return Extraction(kind: "PDF", text: parts.joined(separator: "\n\n"),
                          note: notes.isEmpty ? nil : notes.joined(separator: " "))
    }

    private static func renderPage(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let longest = max(bounds.width, bounds.height)
        guard longest > 0 else { return nil }
        let scale = min(2.0, 1800 / longest)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        return page.thumbnail(of: size, for: .mediaBox).cgImage
    }

    private static func recognizeText(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static func extractImage(_ url: URL, name: String) throws -> Extraction {
        guard let image = downsampledImage(url: url, maxPixel: 2400) else { throw Failure.unreadable(name) }
        let text = ((try? recognizeText(in: image)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fileName = saveAttachmentImage(url)
        let note = text.isEmpty
            ? "No text was found in the image. The picture is only seen by a vision model."
            : "Text read from the image on this iPad with OCR. A vision model also receives the picture itself."
        let labels = classifyLabels(image)
        return Extraction(kind: "Image", text: text, note: note, imageFileName: fileName,
                          imageLabels: labels.isEmpty ? nil : labels)
    }

    /// Scene and object labels from Vision's on-device classifier. Only labels with reasonable confidence are kept.
    private static func classifyLabels(_ image: CGImage) -> [String] {
        let request = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }
        let results = request.results ?? []
        return results
            .filter { $0.confidence >= 0.2 }
            .prefix(6)
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    }

    /// Keeps a smaller JPEG copy in the app's private attachments folder for vision models.
    private static func saveAttachmentImage(_ url: URL) -> String? {
        guard let image = downsampledImage(url: url, maxPixel: 1024),
              let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.85) else { return nil }
        let fileName = UUID().uuidString + ".jpg"
        do {
            try data.write(to: AppPaths.attachments.appendingPathComponent(fileName), options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    private static func downsampledImage(url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: - EPUB books

    /// Reads EPUB package metadata and chapter XHTML directly from the ZIP archive.
    /// Paths are validated and entries are never extracted to disk or followed outside the archive.
    private static func extractEPUB(_ url: URL, name: String) throws -> Extraction {
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw Failure.unreadable("\\(name) is not a valid EPUB archive.")
        }
        let entries = Array(archive).filter { $0.type == .file }
        guard entries.count <= 1_000 else { throw Failure.tooLarge(name) }
        guard let container = entries.first(where: { $0.path == "META-INF/container.xml" }) else {
            throw Failure.unreadable("\\(name) has no EPUB container metadata.")
        }
        var budget = maxOfficeExpandedBytes
        let containerData = try readOfficeEntry(container, archive: archive, name: name, remainingBudget: &budget)
        let containerXML = String(decoding: containerData, as: UTF8.self)
        guard let packagePath = Self.xmlAttribute("full-path", in: containerXML),
              !packagePath.hasPrefix("/"), !packagePath.contains(".."), !packagePath.contains(":") else {
            throw Failure.unreadable("\\(name) has an invalid EPUB package path.")
        }
        guard let packageEntry = entries.first(where: { $0.path == packagePath }) else {
            throw Failure.unreadable("\\(name) is missing its EPUB package document.")
        }
        let packageData = try readOfficeEntry(packageEntry, archive: archive, name: name, remainingBudget: &budget)
        let packageXML = String(decoding: packageData, as: UTF8.self)
        let manifestItems = Self.regexCaptures(#"(?is)<item\\b[^>]*>"#, in: packageXML)
        var chapterPaths: [String: String] = [:]
        for item in manifestItems {
            guard let id = Self.xmlAttribute("id", in: item),
                  let href = Self.xmlAttribute("href", in: item),
                  let mediaType = Self.xmlAttribute("media-type", in: item),
                  mediaType.contains("html") else { continue }
            let decoded = href.removingPercentEncoding ?? href
            let parts = decoded.split(separator: "/")
            guard !decoded.hasPrefix("/"), !decoded.contains(":"),
                  !parts.contains(".."), !decoded.contains("\\\\") else { continue }
            let base = (packagePath as NSString).deletingLastPathComponent
            let fullPath = base.isEmpty ? decoded : (base as NSString).appendingPathComponent(decoded)
            chapterPaths[id] = fullPath
        }
        let spineRefs = Self.regexCaptures(#"(?is)<itemref\\b[^>]*>"#, in: packageXML)
            .compactMap { Self.xmlAttribute("idref", in: $0) }
        guard !spineRefs.isEmpty else { throw Failure.noText(name, "The EPUB has no readable chapters.") }
        let entryByPath = Dictionary(uniqueKeysWithValues: entries.map { ($0.path, $0) })
        var chapters: [String] = []
        for (index, id) in spineRefs.prefix(200).enumerated() {
            guard let path = chapterPaths[id], let entry = entryByPath[path] else { continue }
            let data = try readOfficeEntry(entry, archive: archive, name: name, remainingBudget: &budget)
            let html = String(decoding: data, as: UTF8.self)
            let text = Self.stripHTML(html)
                .replacingOccurrences(of: #"\\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { chapters.append("Chapter \\(index + 1)\\n\\(text)") }
        }
        let output = chapters.joined(separator: "\\n\\n")
        guard !output.isEmpty else { throw Failure.noText(name, "No readable EPUB chapter text was found.") }
        return Extraction(kind: "EPUB book", text: String(output.prefix(maxStoredCharacters)),
                          note: "Book chapters were extracted locally in reading order. Images, layout, footnotes, and embedded media are not reconstructed.")
    }

    private static func xmlAttribute(_ name: String, in tag: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        return Self.regexCaptures("(?is)\\\\b" + escaped + "\\\\s*=\\\\s*[\\\"']([^\\\"']+)[\\\"']", in: tag).first
    }

    // MARK: - Office Open XML

    /// Reads DOCX, XLSX and PPTX XML entries in memory. It never unpacks paths to disk,
    /// executes embedded content, or follows archive-supplied links.
    private static func extractOffice(_ url: URL, name: String, ext: String) throws -> Extraction {
        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw Failure.unreadable("\(name) is not a valid Office Open XML archive.")
        }

        let entries = Array(archive).filter { $0.type == .file }
        guard entries.count <= 500 else {
            throw Failure.tooLarge("\(name) contains too many archive entries to inspect safely.")
        }
        var remainingBudget = maxOfficeExpandedBytes
        let output: String
        let kind: String
        let note: String

        switch ext {
        case "docx":
            guard let entry = entries.first(where: { $0.path == "word/document.xml" }) else {
                throw Failure.unreadable("\(name) has no readable Word document body.")
            }
            let data = try readOfficeEntry(entry, archive: archive, name: name, remainingBudget: &remainingBudget)
            output = Self.decodeOfficeXMLText(String(decoding: data, as: UTF8.self))
            kind = "Word document"
            note = "Text extracted locally from the DOCX body. Formatting, images, layout, and embedded objects are not reconstructed."
        case "pptx":
            let slides = entries
                .filter { $0.path.range(of: #"^ppt/slides/slide[0-9]+\.xml$"#, options: .regularExpression) != nil }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            guard !slides.isEmpty else {
                throw Failure.unreadable("\(name) has no readable presentation slides.")
            }
            var sections: [String] = []
            for (index, entry) in slides.prefix(200).enumerated() {
                let data = try readOfficeEntry(entry, archive: archive, name: name, remainingBudget: &remainingBudget)
                let text = Self.decodeOfficeXMLText(String(decoding: data, as: UTF8.self))
                if !text.isEmpty { sections.append("Slide \(index + 1)\n\(text)") }
            }
            output = sections.joined(separator: "\n\n")
            kind = "Presentation"
            note = "Text extracted locally from PPTX slides. Slide layout, charts, animations, notes, and embedded media are not reconstructed."
        case "xlsx":
            let sharedStrings: [String]
            if let sharedEntry = entries.first(where: { $0.path == "xl/sharedStrings.xml" }) {
                let data = try readOfficeEntry(sharedEntry, archive: archive, name: name, remainingBudget: &remainingBudget)
                sharedStrings = Self.regexCaptures(#"(?is)<si\b[^>]*>(.*?)</si>"#,
                                                    in: String(decoding: data, as: UTF8.self))
                    .map { Self.decodeOfficeXMLText($0) }
            } else {
                sharedStrings = []
            }

            let sheets = entries
                .filter { $0.path.range(of: #"^xl/worksheets/sheet[0-9]+\.xml$"#, options: .regularExpression) != nil }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            guard !sheets.isEmpty else {
                throw Failure.unreadable("\(name) has no readable worksheets.")
            }
            var sections: [String] = []
            var rowCount = 0

            for (sheetIndex, entry) in sheets.prefix(40).enumerated() {
                let data = try readOfficeEntry(entry, archive: archive, name: name, remainingBudget: &remainingBudget)
                let xml = String(decoding: data, as: UTF8.self)
                let rowBlocks = Self.regexCaptures(#"(?is)<row\b[^>]*>(.*?)</row>"#, in: xml)
                var lines = ["Worksheet \(sheetIndex + 1)"]
                for (rowIndex, rowXML) in rowBlocks.enumerated() {
                    guard rowCount < maxSpreadsheetRows else { break }
                    let cells = Self.regexCaptureGroups(#"(?is)<c\b([^>]*)>(.*?)</c>"#, in: rowXML)
                    var values: [String] = []
                    for (attributes, body) in cells {
                        let reference = Self.regexCaptures(#"(?i)\br=["']([^"']+)["']"#, in: attributes).first ?? "?"
                        let type = Self.regexCaptures(#"(?i)\bt=["']([^"']+)["']"#, in: attributes).first ?? ""
                        let raw = Self.regexCaptures(#"(?is)<v\b[^>]*>(.*?)</v>"#, in: body).first
                            ?? Self.regexCaptures(#"(?is)<t\b[^>]*>(.*?)</t>"#, in: body).joined()
                        var value = Self.decodeOfficeXMLText(raw)
                        if type == "s", let index = Int(value), sharedStrings.indices.contains(index) {
                            value = sharedStrings[index]
                        }
                        if !value.isEmpty { values.append("\(reference)=\(value)") }
                    }
                    if !values.isEmpty {
                        lines.append("Row \(rowIndex + 1): " + values.joined(separator: " | "))
                        rowCount += 1
                    }
                }
                sections.append(lines.joined(separator: "\n"))
                if rowCount >= maxSpreadsheetRows { break }
            }
            output = sections.joined(separator: "\n\n")
            kind = "Spreadsheet"
            note = "Cell values extracted locally from XLSX sheets. Formulas are not recalculated, formatting is flattened, and dates may appear as spreadsheet serial values."
        default:
            throw Failure.unsupported(name, "This Office format is not supported.")
        }

        let cleaned = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw Failure.noText(name, "No readable text was found in the Office file.")
        }
        return Extraction(kind: kind, text: String(cleaned.prefix(maxStoredCharacters)),
                          note: note, imageFileName: nil, imageLabels: nil)
    }

    private static func readOfficeEntry(_ entry: Entry, archive: Archive, name: String,
                                        remainingBudget: inout Int) throws -> Data {
        guard remainingBudget > 0, entry.uncompressedSize <= UInt64(remainingBudget) else {
            throw Failure.tooLarge(name)
        }
        var data = Data()
        let entryBudget = remainingBudget
        do {
            try archive.extract(entry, consumer: { chunk in
                guard data.count + chunk.count <= entryBudget else {
                    throw Failure.tooLarge(name)
                }
                data.append(chunk)
            })
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.unreadable("A document section inside \(name) could not be decompressed.")
        }
        remainingBudget -= data.count
        return data
    }

    /// Small XML text decoder shared by Office formats and unit tests. It flattens
    /// paragraphs and table cells but does not execute or resolve XML relationships.
    static func decodeOfficeXMLText(_ source: String) -> String {
        var value = source
        value = value.replacingOccurrences(of: #"<(?:w:tab|a:tab|tab)\s*/>"#,
                                           with: "\t", options: .regularExpression)
        value = value.replacingOccurrences(of: #"</(?:w:tc|a:tc|tc)>"#,
                                           with: "\t", options: .regularExpression)
        value = value.replacingOccurrences(of: #"</(?:w:p|a:p|p|row|tr)>"#,
                                           with: "\n", options: .regularExpression)
        value = value.replacingOccurrences(of: #"<[^>]+>"#,
                                           with: " ", options: .regularExpression)
        for (entity, replacement) in [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&nbsp;", " ")
        ] {
            value = value.replacingOccurrences(of: entity, with: replacement)
        }
        return value
            // XML element replacement inserts a separator after opening tags; remove that
            // indentation when it follows a paragraph boundary.
            .replacingOccurrences(of: #"\n[^\S\n]+"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"[^\S\n]+\n"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func regexCaptures(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > 1, let result = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[result])
        }
    }

    private static func regexCaptureGroups(_ pattern: String, in text: String) -> [(String, String)] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > 2,
                  let first = Range(match.range(at: 1), in: text),
                  let second = Range(match.range(at: 2), in: text) else { return nil }
            return (String(text[first]), String(text[second]))
        }
    }

    private static func extractRich(_ url: URL, name: String, ext: String) throws -> Extraction {
        if ext == "html" || ext == "htm" {
            // Read HTML as text so no remote resources are fetched while parsing.
            let raw = try readText(url, name: name)
            return Extraction(kind: "Web page", text: stripHTML(raw),
                              note: "HTML tags were removed and scripts and styles were ignored. Layout is flattened.")
        }
        let kind = "Rich text"
        let type: NSAttributedString.DocumentType = .rtf
        do {
            let attributed = try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil)
            return Extraction(kind: kind, text: attributed.string,
                              note: "Text extracted from the document on this iPad. Tables are flattened into lines and images are not included.")
        } catch {
            throw Failure.unreadable(name)
        }
    }

    private static func stripHTML(_ html: String) -> String {
        var text = html
        for pattern in ["<script[\\s\\S]*?</script>", "<style[\\s\\S]*?</style>"] {
            text = text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</(p|div|li|h[1-6]|tr)>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities = [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'")]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        return text
    }

    private static func extractCSV(_ url: URL, name: String) throws -> Extraction {
        let content = try readText(url, name: name)
        guard content.utf8.count <= maxCSVBytes else { throw Failure.tooLarge(name) }
        let rows = parseCSV(content)
        guard let header = rows.first, !header.isEmpty else {
            throw Failure.noText(name, "The CSV has no header row.")
        }

        let body = Array(rows.dropFirst().prefix(maxSpreadsheetRows))
        var sections: [String] = ["Columns: " + header.joined(separator: ", ")]
        for start in stride(from: 0, to: body.count, by: 50) {
            let slice = body[start..<min(start + 50, body.count)]
            let lines = slice.enumerated().map { offset, row -> String in
                let number = start + offset + 1
                let pairs = header.enumerated().map { index, column -> String in
                    let value = index < row.count ? row[index] : ""
                    return "\(column)=\(value)"
                }
                return "Row \(number): " + pairs.joined(separator: "; ")
            }
            sections.append("[Rows \(start + 1)–\(start + slice.count)]\n" + lines.joined(separator: "\n"))
        }

        var note = "Read from the CSV on this iPad. The first row is treated as column names."
        if rows.count - 1 > body.count {
            note += " Only the first \(maxSpreadsheetRows) rows were kept."
        }
        return Extraction(kind: "Spreadsheet", text: sections.joined(separator: "\n\n"), note: note)
    }

    /// RFC 4180 style parser: quoted fields, doubled quotes, and CR, LF or CRLF line endings.
    static func parseCSV(_ text: String) -> [[String]] {
        let chars = Array(text)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var i = 0
        while i < chars.count {
            let character = chars[i]
            if inQuotes {
                if character == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    inQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\n", "\r", "\r\n":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                default:
                    field.append(character)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }

    private static func extractText(_ url: URL, name: String, ext: String) throws -> Extraction {
        let text = try readText(url, name: name)
        switch ext {
        case "md", "markdown":
            return Extraction(kind: "Markdown", text: text, note: nil)
        case "txt", "log":
            return Extraction(kind: "Text", text: text, note: nil)
        case "json", "xml", "yaml", "yml", "toml", "ini":
            return Extraction(kind: "Data", text: text, note: nil)
        default:
            return Extraction(kind: "Source code", text: text,
                              note: "Read as plain text. The code is not compiled or run.")
        }
    }

    private static func readText(_ url: URL, name: String) throws -> String {
        let data = try Data(contentsOf: url)
        guard !data.prefix(4096).contains(0) else { throw Failure.binary(name) }
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .isoLatin1) { return text }
        throw Failure.unreadable(name)
    }

    private static func transcribe(_ url: URL, name: String,
                                   progress: @escaping @Sendable (String) -> Void) async throws -> Extraction {
        let asset = AVURLAsset(url: url)
        let duration = try? await asset.load(.duration)
        let seconds = duration?.seconds ?? 0
        guard seconds > 0 else { throw Failure.unreadable(name) }
        guard seconds <= maxAudioSeconds else { throw Failure.tooLong(name) }

        let authorized = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard authorized else { throw Failure.speechPermission }
        guard let recognizer = SFSpeechRecognizer(locale: .current), recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
            throw Failure.onDeviceUnavailable
        }

        progress("Transcribing \(name) on this iPad")
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false

        let transcript: String = try await withCheckedThrowingContinuation { continuation in
            var finished = false
            _ = recognizer.recognitionTask(with: request) { result, error in
                guard !finished else { return }
                if let error {
                    finished = true
                    continuation.resume(throwing: error)
                } else if let result, result.isFinal {
                    finished = true
                    continuation.resume(returning: result.bestTranscription.formattedString)
                }
            }
        }
        return Extraction(kind: "Audio", text: transcript,
                          note: "Transcribed on this iPad with on-device speech recognition. Speaker names and timestamps are not included.")
    }
}
