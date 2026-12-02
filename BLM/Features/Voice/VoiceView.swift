import SwiftUI

struct VoiceView: View {
    @EnvironmentObject private var speech: SpeechService
    @EnvironmentObject private var generation: GenerationService
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var settings: AppSettings

    @State private var voiceConversationID: UUID?
    @State private var autoSpeak = true

    private var orbMode: AssistantOrb.Mode {
        if speech.isListening { return .listening }
        if speech.isSpeaking { return .speaking }
        if generation.isGenerating { return .working }
        return .idle
    }

    private var lastReply: ChatMessageRecord? {
        guard let id = voiceConversationID, let conversation = store.conversation(id) else { return nil }
        return conversation.messages.last { $0.role == .assistant && $0.errorText == nil && !$0.text.isEmpty }
    }

    private var statusText: String {
        if speech.isListening { return "Listening…" }
        if speech.isSpeaking { return "Speaking" }
        if generation.isGenerating { return "Thinking…" }
        return "Tap the microphone to talk"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                PageHeader(eyebrow: "Voice", title: "Voice conversation",
                           subtitle: "Speak, and BLM answers with your selected local model.")
                    .frame(maxWidth: .infinity, alignment: .leading)

                AssistantOrb(mode: orbMode, size: 170, accent: settings.accent.color)
                    .padding(.vertical, 10)
                    .animation(.spring(response: 0.4, dampingFraction: 0.8), value: orbMode)

                Text(statusText)
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                    .contentTransition(.opacity)

                micButton

                if !speech.transcript.isEmpty {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("YOU SAID").font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(.white.opacity(0.4))
                            Text(speech.transcript).font(.system(size: 15)).textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                if let reply = lastReply {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("BLM").font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(.tint)
                            MarkdownText(source: reply.text)
                            HStack {
                                Button { speech.speak(reply.text) } label: { Label("Replay", systemImage: "speaker.wave.2") }
                                if speech.isSpeaking {
                                    Button { speech.stopSpeaking() } label: { Label("Stop", systemImage: "stop.fill") }
                                }
                                Spacer()
                                Button { if let id = voiceConversationID { router.openConversation(id) } } label: {
                                    Label("Open in chat", systemImage: "bubble.left")
                                }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                VStack(spacing: 8) {
                    Toggle("Read replies aloud", isOn: $autoSpeak)
                        .font(.system(size: 13))
                    if speech.recognitionMayUseNetwork {
                        Label("This language isn’t available for on-device recognition. Apple may process your speech on its servers.",
                              systemImage: "network")
                            .font(.system(size: 11)).foregroundStyle(.orange.opacity(0.9))
                    } else {
                        Label("Speech is recognized on this iPad.", systemImage: "lock.shield")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    }
                    if models.selectedModel.map({ models.isInstalled($0) }) != true {
                        Label("Install a model in Models to get replies.", systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11)).foregroundStyle(.orange)
                    }
                    if let error = speech.errorMessage {
                        Text(error).font(.system(size: 11)).foregroundStyle(.red.opacity(0.9)).multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 28)
            }
            .padding(28)
            .frame(maxWidth: .infinity)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: speech.transcript)
        }
        .onChange(of: generation.isGenerating) { wasGenerating, isGenerating in
            guard wasGenerating, !isGenerating, autoSpeak, let reply = lastReply else { return }
            speech.speak(reply.text)
        }
    }

    private var micButton: some View {
        Button {
            if speech.isListening {
                speech.stopListening()
            } else {
                speech.stopSpeaking()
                Task {
                    await speech.startListening { text in
                        sendTranscript(text)
                    }
                }
            }
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(speech.isListening ? Color.red.opacity(0.6) : settings.accent.color.opacity(0.4), lineWidth: 2)
                    .frame(width: 96, height: 96)
                    .scaleEffect(speech.isListening ? 1.12 : 1)
                    .animation(speech.isListening ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .default, value: speech.isListening)
                Circle()
                    .fill(speech.isListening ? Color.red : settings.accent.color)
                    .frame(width: 72, height: 72)
                    .overlay(Image(systemName: speech.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 24, weight: .bold)).foregroundStyle(.black))
            }
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(generation.isGenerating)
        .accessibilityLabel(speech.isListening ? "Stop listening" : "Start listening")
    }

    private func sendTranscript(_ text: String) {
        guard !generation.isGenerating else { return }
        let id: UUID
        if let existing = voiceConversationID, store.conversation(existing) != nil {
            id = existing
        } else {
            id = store.create(modelID: models.selectedModelID)
            store.rename(id, to: "Voice conversation")
            voiceConversationID = id
        }
        generation.send(text, attachments: [], in: id)
    }
}
