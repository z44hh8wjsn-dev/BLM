import AVFoundation
import Foundation
import Combine
import Vision
import UIKit

/// Camera-only scene observer. It uses Vision on-device classification and text recognition,
/// and speaks only when the detected scene meaningfully changes.
final class CameraVisionService: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published private(set) var permissionDenied = false
    @Published private(set) var isRunning = false
    @Published private(set) var isAnalyzing = false
    @Published private(set) var sceneTitle = "Point the camera at something"
    @Published private(set) var sceneDetails = "BLM will identify visible objects and read visible text."
    @Published private(set) var lastUpdated: Date?

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.BLM.camera.session")
    private let visionQueue = DispatchQueue(label: "com.BLM.camera.vision", qos: .userInitiated)
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var videoOutput = AVCaptureVideoDataOutput()
    private var lastAnalysis = Date.distantPast
    private var forceNextAnalysis = false
    private var lastSceneKey = ""
    private var isConfigured = false
    private var isSpeakingEnabled = true
    private var lastSpokenAt = Date.distantPast

    func setSpeakingEnabled(_ enabled: Bool) {
        isSpeakingEnabled = enabled
        if !enabled { stopSpeaking() }
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async { self?.permissionDenied = !granted }
                if granted { self?.configureAndStart() }
            }
        default:
            DispatchQueue.main.async { self.permissionDenied = true }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isRunning = false }
        }
        stopSpeaking()
    }

    func stopSpeaking() {
        speechSynthesizer.stopSpeaking(at: .immediate)
    }

    func analyzeNow() {
        visionQueue.async { [weak self] in self?.forceNextAnalysis = true }
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .high
                guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: camera),
                      self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    return
                }
                self.session.addInput(input)
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                self.videoOutput.setSampleBufferDelegate(self, queue: self.visionQueue)
                if self.session.canAddOutput(self.videoOutput) { self.session.addOutput(self.videoOutput) }
                self.session.commitConfiguration()
                self.isConfigured = true
            }
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async { self.isRunning = self.session.isRunning }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        guard (forceNextAnalysis || now.timeIntervalSince(lastAnalysis) >= 1.4),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        forceNextAnalysis = false
        lastAnalysis = now
        DispatchQueue.main.async { self.isAnalyzing = true }

        let classify = VNClassifyImageRequest()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right)
        do {
            try handler.perform([classify, text])
            let observations = classify.results ?? []
            let top = observations.prefix(3).filter { $0.confidence >= 0.12 }
            let title = top.first?.identifier
                .replacingOccurrences(of: ",", with: "")
                .capitalized ?? "Scene detected"
            let labels = top.map { $0.identifier.replacingOccurrences(of: ",", with: "") }
            let recognizedText = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                .prefix(3).joined(separator: " · ")
            let details = [labels.joined(separator: " · "), recognizedText.isEmpty ? nil : "Text: " + recognizedText]
                .compactMap { $0 }.joined(separator: "\n")
            let key = (labels.first ?? title) + "|" + recognizedText
            DispatchQueue.main.async {
                self.isAnalyzing = false
                self.sceneTitle = title
                self.sceneDetails = details.isEmpty ? "Keep the object in view while BLM analyzes the scene." : details
                self.lastUpdated = Date()
                if key != self.lastSceneKey {
                    self.lastSceneKey = key
                    self.speakSceneChange(title: title, details: details)
                }
            }
        } catch {
            DispatchQueue.main.async { self.isAnalyzing = false }
        }
    }

    private func speakSceneChange(title: String, details: String) {
        // Always interrupt stale narration as soon as the scene changes, even during cooldown.
        stopSpeaking()
        guard isSpeakingEnabled else { return }
        lastSpokenAt = Date()
        let summary = details.components(separatedBy: "\n").first ?? title
        let utterance = AVSpeechUtterance(string: "I see \(title). \(summary).")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speechSynthesizer.speak(utterance)
    }
}
