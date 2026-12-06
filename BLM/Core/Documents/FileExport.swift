import CoreText
import SwiftUI
import UIKit

/// Formats BLM can write on this device. Each one produces a real file on disk.
enum ExportFormat: String, CaseIterable, Identifiable {
    case pdf, txt, md, csv, json, html

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pdf: return "PDF"
        case .txt: return "Text"
        case .md: return "Markdown"
        case .csv: return "CSV"
        case .json: return "JSON"
        case .html: return "HTML"
        }
    }
}

enum FileExporter {
    enum Failure: LocalizedError {
        case empty
        case invalidJSON
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .empty:
                return "There is nothing to export yet."
            case .invalidJSON:
                return "This reply is not valid JSON, so it was not saved as a .json file. Save it as Text instead."
            case .writeFailed(let reason):
                return "The file could not be written. \(reason)"
            }
        }
    }

    /// Writes a new file into the app's exports folder. Source messages and attachments are never changed.
    static func write(_ text: String, title: String, as format: ExportFormat) throws -> URL {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { throw Failure.empty }
        if format == .json {
            let valid = (try? JSONSerialization.jsonObject(with: Data(body.utf8), options: [.fragmentsAllowed])) != nil
            guard valid else { throw Failure.invalidJSON }
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BLMExports", isDirectory: true)
        let url = uniqueURL(in: folder, base: sanitized(title), ext: format.rawValue)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if format == .pdf {
                try renderPDF(body, to: url)
            } else {
                try body.write(to: url, atomically: true, encoding: .utf8)
            }
        } catch {
            throw Failure.writeFailed(error.localizedDescription)
        }
        return url
    }

    private static func sanitized(_ title: String) -> String {
        let kept = title.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }
        let trimmed = kept.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "BLM export" : String(trimmed.prefix(60))
    }

    private static func uniqueURL(in folder: URL, base: String, ext: String) -> URL {
        let stamp = Int(Date().timeIntervalSince1970)
        var candidate = folder.appendingPathComponent("\(base) \(stamp).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(stamp) \(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    /// Paginates with CoreText so long replies span several pages instead of being cut off.
    private static func renderPDF(_ text: String, to url: URL) throws {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 54
        let attributed = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 11),
            .foregroundColor: UIColor.black
        ])
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        try renderer.writePDF(to: url) { context in
            var location = 0
            repeat {
                context.beginPage()
                let cg = context.cgContext
                cg.saveGState()
                cg.translateBy(x: 0, y: pageRect.height)
                cg.scaleBy(x: 1, y: -1)
                let frameRect = CGRect(x: margin, y: margin,
                                       width: pageRect.width - margin * 2,
                                       height: pageRect.height - margin * 2)
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: location, length: 0),
                                                     CGPath(rect: frameRect, transform: nil), nil)
                CTFrameDraw(frame, cg)
                let visible = CTFrameGetVisibleStringRange(frame)
                cg.restoreGState()
                guard visible.length > 0 else { break }
                location += visible.length
            } while location < attributed.length
        }
    }
}

/// Shows what will be saved, lets the user choose a format, and hands the new file to the share sheet.
/// The share sheet's "Save to Files" option is the native save path. The original reply is untouched.
struct ExportSheet: View {
    let text: String
    let title: String

    @Environment(\.dismiss) private var dismiss
    @State private var format: ExportFormat = .pdf
    @State private var file: URL?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Format", selection: $format) {
                    ForEach(ExportFormat.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: format) { _, _ in prepare() }

                ScrollView {
                    Text(String(text.prefix(4_000)))
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 260)

                if let file {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.lastPathComponent)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Text(sizeText(file))
                                .font(.system(size: 11))
                                .foregroundStyle(Palette.secondaryText)
                        }
                        Spacer(minLength: 8)
                        ShareLink(item: file) {
                            Label("Save or share", systemImage: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .adaptiveGlassButtonStyle()
                        .buttonBorderShape(.capsule)
                    }
                    .padding(14)
                    // This is information, not a floating control: keep the file row
                    // visually quiet and let the ShareLink receive native Liquid Glass.
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.045))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7)
                    }
                } else if let errorText {
                    Text(errorText)
                        .font(.system(size: 12))
                        .foregroundStyle(.red.opacity(0.9))
                }
                Spacer(minLength: 0)
            }
            .padding(24)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { prepare() }
        }
    }

    private func prepare() {
        do {
            file = try FileExporter.write(text, title: title, as: format)
            errorText = nil
        } catch {
            file = nil
            errorText = error.localizedDescription
        }
    }

    private func sizeText(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) + " · " + format.title
    }
}
