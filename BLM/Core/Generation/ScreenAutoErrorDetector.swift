import Combine
import CoreGraphics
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
        let textMatch = ScreenErrorHeuristics.match(in: lines)
        let backgroundIssue = backgroundEdgeMismatch(in: cgImage)
        guard textMatch != nil || backgroundIssue != nil else {
            lastReportedFingerprint = nil
            return nil
        }

        let reportTitle = textMatch?.title ?? "Possible background fit issue"
        var evidenceLines = textMatch?.evidence.map { "• \($0)" } ?? []
        if let backgroundIssue {
            evidenceLines.append("• \(backgroundIssue)")
        }
        let evidence = evidenceLines.joined(separator: "\n")
        let fingerprint = screenName + "|" + reportTitle + "|" + evidence
        guard fingerprint != lastReportedFingerprint else { return nil }
        lastReportedFingerprint = fingerprint
        let scene = labels.isEmpty ? "No reliable scene labels were returned." : labels.joined(separator: ", ")
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let details = """
        BLM's automatic screen audit found a possible issue on the visible screen.

        Screen: \(screenName)
        Time: \(timestamp)

        Findings from local screen analysis:
        \(evidence)

        Visual labels from Apple Vision:
        \(scene)

        The screenshot was analyzed in memory on this iPad. It was not saved or uploaded.
        Review this draft and add what you were doing before the problem appeared.
        """
        return AutoBugReportDraft(title: reportTitle, details: details, screenName: screenName)
    }

    /// Looks for a flat edge band that sharply differs from the nearby screen background.
    /// The check is deliberately conservative and requires at least two independent edges
    /// to reduce false positives from normal gradients, cards, or status-bar content.
    private func backgroundEdgeMismatch(in image: CGImage) -> String? {
        let width = image.width
        let height = image.height
        guard width > 160, height > 160 else { return nil }

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                  ) else {
                return false
            }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }

        typealias RGB = (Double, Double, Double)
        func color(x: Int, y: Int) -> RGB {
            let safeX = min(max(x, 0), width - 1)
            let safeY = min(max(y, 0), height - 1)
            let offset = safeY * bytesPerRow + safeX * 4
            return (
                Double(pixels[offset]) / 255,
                Double(pixels[offset + 1]) / 255,
                Double(pixels[offset + 2]) / 255
            )
        }
        func average(_ samples: [RGB]) -> RGB {
            guard !samples.isEmpty else { return (0, 0, 0) }
            let count = Double(samples.count)
            return (
                samples.reduce(0) { $0 + $1.0 } / count,
                samples.reduce(0) { $0 + $1.1 } / count,
                samples.reduce(0) { $0 + $1.2 } / count
            )
        }
        func deviation(_ samples: [RGB], from mean: RGB) -> Double {
            guard !samples.isEmpty else { return 0 }
            let total = samples.reduce(0.0) { partial, sample in
                let red = sample.0 - mean.0
                let green = sample.1 - mean.1
                let blue = sample.2 - mean.2
                return partial + sqrt(red * red + green * green + blue * blue)
            }
            return total / Double(samples.count)
        }
        func separated(_ lhs: RGB, _ rhs: RGB) -> Double {
            let red = lhs.0 - rhs.0
            let green = lhs.1 - rhs.1
            let blue = lhs.2 - rhs.2
            return sqrt(red * red + green * green + blue * blue)
        }

        let inset = max(8, min(28, min(width, height) / 36))
        let sampleCount = 18
        let sides = ["top", "bottom", "left", "right"]
        var flaggedSides: [String] = []

        for side in sides {
            var edgeSamples: [RGB] = []
            var innerSamples: [RGB] = []
            for index in 0..<sampleCount {
                let alongX = max(1, min(width - 2, (index + 1) * width / (sampleCount + 1)))
                let alongY = max(1, min(height - 2, (index + 1) * height / (sampleCount + 1)))
                for depth in 1...2 {
                    switch side {
                    case "top":
                        edgeSamples.append(color(x: alongX, y: depth))
                        innerSamples.append(color(x: alongX, y: inset + depth))
                    case "bottom":
                        edgeSamples.append(color(x: alongX, y: height - 1 - depth))
                        innerSamples.append(color(x: alongX, y: height - 1 - inset - depth))
                    case "left":
                        edgeSamples.append(color(x: depth, y: alongY))
                        innerSamples.append(color(x: inset + depth, y: alongY))
                    default:
                        edgeSamples.append(color(x: width - 1 - depth, y: alongY))
                        innerSamples.append(color(x: width - 1 - inset - depth, y: alongY))
                    }
                }
            }

            let edgeMean = average(edgeSamples)
            let innerMean = average(innerSamples)
            let edgeVariation = deviation(edgeSamples, from: edgeMean)
            let innerVariation = deviation(innerSamples, from: innerMean)
            let colorDifference = separated(edgeMean, innerMean)
            if colorDifference > 0.13 && edgeVariation < 0.035 && innerVariation > 0.025 {
                flaggedSides.append(side)
            }
        }

        guard flaggedSides.count >= 2 else { return nil }
        return "The screen's outer background edge looks like a flat strip that does not blend with the adjacent background on the \(flaggedSides.joined(separator: " and ")) edges."
    }
}
