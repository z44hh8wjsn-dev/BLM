import AVFoundation
import Foundation
import Speech

/// Speech-to-text with Apple's Speech framework and text-to-speech with AVSpeechSynthesizer.
/// Recognition uses on-device models when the language supports them. Otherwise Apple may process audio on its servers.
@MainActor
final class SpeechService: NSObject, ObservableObject {
    enum VoiceError: LocalizedError {
        case permissionDenied(String)
        case recognizerUnavailable

        var errorDescription: String? {
            switch self {
            case .permissionDenied(let what): return "\(what) permission is off. Enable it in Settings › BLM."
            case .recognizerUnavailable: return "Speech recognition is not available for your language right now."
            }
        }
    }

    @Published private(set) var isListening = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var transcript = ""
    @Published var errorMessage: String?

    private let recognizer = SFSpeechRecognizer(locale: .current)
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let synthesizer = AVSpeechSynthesizer()
    private var onFinalTranscript: ((String) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// True when the current language cannot be recognized on the device.
    var recognitionMayUseNetwork: Bool {
        !(recognizer?.supportsOnDeviceRecognition ?? false)
    }

    func requestPermissions() async throws {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speechStatus == .authorized else { throw VoiceError.permissionDenied("Speech recognition") }
        guard await AVAudioApplication.requestRecordPermission() else { throw VoiceError.permissionDenied("Microphone") }
    }

    func startListening(onFinal: @escaping (String) -> Void) async {
        errorMessage = nil
        do {
            try await requestPermissions()
            guard let recognizer, recognizer.isAvailable else { throw VoiceError.recognizerUnavailable }
            synthesizer.stopSpeaking(at: .immediate)

            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
            self.request = request
            self.onFinalTranscript = onFinal
            transcript = ""

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            Haptics.tap()

            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                        if result.isFinal { self.finishListening() }
                    }
                    if error != nil { self.finishListening() }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            cancelListening()
        }
    }

    /// Stops the microphone and delivers the final transcript through the callback.
    func stopListening() {
        guard isListening else { return }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        isListening = false
        Haptics.tap()
    }

    func cancelListening() {
        stopListening()
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
        onFinalTranscript = nil
    }

    private func finishListening() {
        let final = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let callback = onFinalTranscript
        cancelListening()
        if !final.isEmpty { callback?(final) }
    }

    func speak(_ text: String) {
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

extension SpeechService: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = true }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
