import Combine
import Foundation
import UIKit
import Vision

/// Always-on local screen inspection. Apple Vision reads visible text and classifies
/// the current BLM screen; no screenshot is uploaded or retained.
@MainActor
final class ScreenAutoErrorDetector: ObservableObject {
    private var isInspecting = false
    private var lastInspection = Date.distantPast
    private var lastReportedFingerprint: String?

    func inspectCurrentScreen(screenName: String) async -> AutoBugReportDraft? {
        guard !isInspecting,
              Date().timeIntervalSince(lastInspection) > 2.5,
              let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow && !$0.isHidden }),
              window.bounds.width > 0, window.bounds.height > 0 else { return nil }
        isInspecting = true
        lastInspection = Date()
        defer { isInspecting = false }

        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.scale = 1
        rendererFormat.opaque = true
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: rendererFormat).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard let cgImage = image.cgImage else { return nil }

        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .fast
        textRequest.usesLanguageCorrection = false
        let classifyRequest = VNClassifyImageRequest()
        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([textRequest, classifyRequest])
        } catch {
            return nil
        }

        let lines = (textRequest.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let labels = (classifyRequest.results ?? [])
            .filter { $0.confidence >= 0.20 }
            .prefix(5)
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
        guard let match = ScreenErrorHeuristics.match(in: lines) else {
            lastReportedFingerprint = nil
            return nil
        }

        let fingerprint = screenName + "|" + match.title + "|" + match.evidence.joined(separator: "|")
        guard fingerprint != lastReportedFingerprint else { return nil }
        lastReportedFingerprint = fingerprint
        let evidence = match.evidence.map { "• \($0)" }.joined(separator: "\n")
        let scene = labels.isEmpty ? "No reliable scene labels were returned." : labels.joined(separator: ", ")
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let details = """
        BLM's automatic screen audit found text that strongly resembles a visible error.

        Screen: \(screenName)
        Time: \(timestamp)

        Text recognized locally by Apple Vision:
        \(evidence)

        Visual labels:
        \(scene)

        This screen was analyzed on the iPad. The screenshot was not saved or uploaded.
        Review this draft and add what you were doing before the problem appeared.
        """
        return AutoBugReportDraft(title: match.title, details: details, screenName: screenName)
    }
}
