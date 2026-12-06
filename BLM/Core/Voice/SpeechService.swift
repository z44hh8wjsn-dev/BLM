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
        case microphoneUnavailable

        var errorDescription: String? {
            switch self {
            case .permissionDenied(let what): return "\(what) permission is off. Enable it in Settings › BLM."
            case .recognizerUnavailable: return "Speech recognition is not available for your language right now."
            case .microphoneUnavailable: return "The microphone is not ready. Close other apps that use audio, then try again."
            }
        }
    }

    @Published private(set) var isListening = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var inputLevel: CGFloat = 0
    @Published private(set) var transcript = ""
    @Published var errorMessage: String?
    @Published var autoPauseEnabled: Bool = UserDefaults.standard.object(forKey: "voice.autoPauseEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoPauseEnabled, forKey: "voice.autoPauseEnabled")
            if !autoPauseEnabled {
                silenceAutoPauseTask?.cancel()
                silenceAutoPauseTask = nil
            }
        }
    }

    private let recognizer = SFSpeechRecognizer(locale: .current)
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let synthesizer = AVSpeechSynthesizer()
    private var onFinalTranscript: ((String) -> Void)?
    private var silenceAutoPauseTask: Task<Void, Never>?
    private var detectedSpeechThisTurn = false
    private let speechActivityThreshold: CGFloat = 0.13
    private let silenceAutoPauseNanoseconds: UInt64 = 1_800_000_000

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
        silenceAutoPauseTask?.cancel()
        silenceAutoPauseTask = nil
        detectedSpeechThisTurn = false
        do {
            try await requestPermissions()
            guard let recognizer, recognizer.isAvailable else { throw VoiceError.recognizerUnavailable }
            synthesizer.stopSpeaking(at: .immediate)
            try startCaptureWithRetry(recognizer: recognizer, onFinal: onFinal)
        } catch {
            errorMessage = error.localizedDescription
            cancelListening()
        }
    }

    /// Stops the microphone and delivers the final transcript through the callback.
    func stopListening() {
        silenceAutoPauseTask?.cancel()
        silenceAutoPauseTask = nil
        detectedSpeechThisTurn = false
        guard isListening else { return }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        isListening = false
        inputLevel = 0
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

    // MARK: Audio capture

    /// The first start can fail while the audio session is still switching categories.
    /// On failure, reset the whole audio graph and try exactly once more.
    private func startCaptureWithRetry(recognizer: SFSpeechRecognizer, onFinal: @escaping (String) -> Void) throws {
        do {
            try attemptCapture(recognizer: recognizer, onFinal: onFinal)
        } catch {
            resetAudioGraph()
            try attemptCapture(recognizer: recognizer, onFinal: onFinal)
        }
    }

    private func attemptCapture(recognizer: SFSpeechRecognizer, onFinal: @escaping (String) -> Void) throws {
        // The session must be active before the input format is valid. Read the format only after that.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceError.microphoneUnavailable
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        self.onFinalTranscript = onFinal
        transcript = ""
        detectedSpeechThisTurn = false
        silenceAutoPauseTask?.cancel()
        silenceAutoPauseTask = nil

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            guard let channel = buffer.floatChannelData?.pointee else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var sum: Float = 0
            for index in 0..<count {
                let sample = channel[index]
                sum += sample * sample
            }
            let rms = sqrt(sum / Float(count))
            let normalized = CGFloat(min(1, max(0, (20 * log10(max(rms, 0.000_01)) + 55) / 55)))
            Task { @MainActor in
                guard let self, self.isListening || self.audioEngine.isRunning else { return }
                self.receiveInputLevel(normalized)
            }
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
    }


    /// Smooths the orb's microphone level and arms a silence timer only after
    /// the user has actually started speaking. Brief gaps are tolerated; a
    /// continuous quiet period automatically ends the recognition request.
    private func receiveInputLevel(_ normalized: CGFloat) {
        inputLevel = max(normalized, inputLevel * 0.72)
        guard autoPauseEnabled, isListening else { return }

        if normalized >= speechActivityThreshold {
            detectedSpeechThisTurn = true
            silenceAutoPauseTask?.cancel()
            silenceAutoPauseTask = nil
            return
        }

        guard detectedSpeechThisTurn, silenceAutoPauseTask == nil else { return }
        silenceAutoPauseTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: self?.silenceAutoPauseNanoseconds ?? 1_800_000_000)
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.isListening, self.autoPauseEnabled else { return }
            self.silenceAutoPauseTask = nil
            self.stopListening()
        }
    }

    /// Returns the engine, tap, request and session to a clean state so the next start begins fresh.
    private func resetAudioGraph() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.reset()
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
        onFinalTranscript = nil
        isListening = false
        inputLevel = 0
        silenceAutoPauseTask?.cancel()
        silenceAutoPauseTask = nil
        detectedSpeechThisTurn = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Speech output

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
