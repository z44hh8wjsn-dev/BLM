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

    private var bubbleState: VoiceBubbleOrb.Mode {
        if speech.isListening { return .listening }
        if speech.isSpeaking { return .speaking }
        if generation.isGenerating { return .processing }
        return .idle
    }

    private var lastReply: ChatMessageRecord? {
        guard let id = voiceConversationID, let conversation = store.conversation(id) else { return nil }
        return conversation.messages.last { $0.role == .assistant && $0.errorText == nil && !$0.text.isEmpty }
    }

    private var statusText: String {
        if speech.isListening {
            return speech.autoPauseEnabled ? "Listening · auto-pause after silence" : "Listening…"
        }
        if speech.isSpeaking { return "Speaking" }
        if generation.isGenerating { return "Thinking…" }
        return "Tap the microphone to talk"
    }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            let orbSize = max(104, min(164, geometry.size.height * (landscape ? 0.22 : 0.18)))

            Group {
                if landscape {
                    AdaptiveScrollView(maxContentWidth: 1180) {
                        HStack(alignment: .top, spacing: 24) {
                            voiceHero(orbSize: orbSize)
                                .frame(maxWidth: 340)
                            voiceDetails
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else {
                    AdaptiveScrollView(maxContentWidth: 760) {
                        VStack(spacing: 18) {
                            voiceHero(orbSize: orbSize)
                            voiceDetails
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: generation.isGenerating) { wasGenerating, isGenerating in
            guard wasGenerating, !isGenerating, autoSpeak, let reply = lastReply else { return }
            speech.speak(reply.text)
        }
    }

    private func voiceHero(orbSize: CGFloat) -> some View {
        VStack(spacing: 14) {
            PageHeader(eyebrow: "Voice", title: "Voice conversation",
                       subtitle: "Speak, and BLM answers with your selected local model.")
                .frame(maxWidth: .infinity, alignment: .leading)
            VoiceBubbleOrb(mode: bubbleState, level: speech.inputLevel, size: orbSize)
                .softAppear(delay: 0.08, distance: 8, scale: 0.94)
            Text(statusText)
                .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                .contentTransition(.opacity)
                .softAppear(delay: 0.16, distance: 8)
            micButton
                .softAppear(delay: 0.22, distance: 10, scale: 0.97)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var voiceDetails: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !speech.transcript.isEmpty {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("YOU SAID")
                            .font(.system(size: 10, weight: .bold)).tracking(1.5)
                            .foregroundStyle(.white.opacity(0.4))
                        Text(speech.transcript)
                            .font(.system(size: 15)).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .transition(BLMTransitions.glass)
            }

            if let reply = lastReply {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("BLM")
                            .font(.system(size: 10, weight: .bold)).tracking(1.5)
                            .foregroundStyle(.tint)
                        MarkdownText(source: reply.text)
                        HStack {
                            Button { speech.speak(reply.text) } label: {
                                Label("Replay", systemImage: "speaker.wave.2")
                            }
                            if speech.isSpeaking {
                                Button { speech.stopSpeaking() } label: {
                                    Label("Stop", systemImage: "stop.fill")
                                }
                            }
                            Spacer(minLength: 8)
                            Button {
                                if let id = voiceConversationID { router.openConversation(id) }
                            } label: {
                                Label("Open in chat", systemImage: "bubble.left")
                            }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .transition(BLMTransitions.glass)
            }

            VStack(spacing: 10) {
                Toggle("Read replies aloud", isOn: $autoSpeak)
                    .font(.system(size: 13))
                Toggle(isOn: $speech.autoPauseEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Auto-pause after silence")
                            .font(.system(size: 13, weight: .medium))
                        Text("Automatically finishes listening after 1.8 seconds of quiet.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.46))
                    }
                }
                .tint(.cyan)
                if speech.recognitionMayUseNetwork {
                    Label("This language isn’t available for on-device recognition. Apple may process your speech on its servers.",
                          systemImage: "network")
                        .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Label("Speech is recognized on this iPad.", systemImage: "lock.shield")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                }
                if models.selectedModel.map({ models.isInstalled($0) }) != true {
                    Label("Install a model in Models to get replies.", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                }
                if let error = speech.errorMessage {
                    Text(error)
                        .font(.system(size: 11)).foregroundStyle(.red.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .liquidGlass(cornerRadius: 18)
            .softAppear(delay: 0.30, distance: 10)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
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
                    .strokeBorder(Color.white.opacity(speech.isListening ? 0.75 : 0.25), lineWidth: 1.5)
                    .frame(width: 96, height: 96)
                    .scaleEffect(speech.isListening ? 1.08 : 1)
                    .animation(.spring(response: 0.45, dampingFraction: 0.75), value: speech.isListening)
                Circle()
                    .fill(Color.white)
                    .frame(width: 72, height: 72)
                    .overlay(Image(systemName: speech.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 24, weight: .medium)).foregroundStyle(.black))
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
