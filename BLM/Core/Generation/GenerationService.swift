import Foundation
import MLXLMCommon

/// Runs one generation at a time. Streams tokens into the active conversation, supports stop and
/// regenerate, and keeps partial replies if generation is interrupted.
@MainActor
final class GenerationService: ObservableObject {
    enum Status: Equatable {
        case idle
        case loadingModel
        case generating
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var activeConversationID: UUID?
    @Published private(set) var isThinking = false
    /// Published so views refresh when a reply starts or ends. A computed property would not notify them.
    @Published private(set) var isGenerating = false
    /// MLX's active memory in bytes, read after the last reply. Shown on the AI Booster dashboard.
    @Published private(set) var lastMLXActiveBytes = 0

    private var task: Task<Void, Never>?
    private let store: ConversationStore
    private let models: ModelManager
    private let settings: AppSettings
    private let engine: InferenceEngine

    let booster: AIBooster

    init(store: ConversationStore, models: ModelManager, settings: AppSettings, engine: InferenceEngine, booster: AIBooster) {
        self.store = store
        self.models = models
        self.settings = settings
        self.engine = engine
        self.booster = booster
    }

    func send(_ text: String, attachments: [AttachedDocument], in conversationID: UUID) {
        guard !isGenerating, !InferenceLease.agentRunning, store.conversation(conversationID) != nil else { return }
        let message = ChatMessageRecord(role: .user, text: text, attachments: attachments)
        store.update(conversationID) { $0.messages.append(message) }
        store.autoTitleIfNeeded(conversationID)
        startAssistantTurn(in: conversationID)
    }

    /// Removes the last assistant reply and generates it again from the same prompt.
    func regenerate(in conversationID: UUID) {
        guard !isGenerating, let conversation = store.conversation(conversationID),
              conversation.messages.last?.role == .assistant else { return }
        store.update(conversationID) { $0.messages.removeLast() }
        startAssistantTurn(in: conversationID)
    }

    func stop() {
        task?.cancel()
    }

    /// Frees model memory when iOS warns that memory is low and no reply is being generated.
    func handleMemoryWarning() {
        guard !isGenerating else { return }
        Task { await engine.unload() }
    }

    private func startAssistantTurn(in conversationID: UUID) {
        guard let model = models.selectedModel, models.isInstalled(model) else {
            appendError("Choose an installed model in Models before sending.", in: conversationID)
            status = .failed("No model selected")
            return
        }
        let placeholder = ChatMessageRecord(role: .assistant, text: "")
        store.update(conversationID) {
            $0.modelID = model.id
            $0.messages.append(placeholder)
        }
        guard let conversation = store.conversation(conversationID) else { return }

        let transcript = PromptBuilder.history(
            for: Array(conversation.messages.dropLast()),
            system: settings.systemInstructions.replacingOccurrences(of: "{model}", with: model.name),
            characterBudget: Int(Double(settings.contextBudget) * booster.decision(modelGB: model.downloadSizeGB, mlxActiveBytes: 0).mode.contextScale),
            visionEnabled: model.supportsVision)
        // Map the dependency-free transcript to MLX chat messages at the MLX boundary.
        let history: [Chat.Message] = transcript.map { message in
            switch message.role {
            case .system: return Chat.Message.system(message.content)
            case .user: return Chat.Message.user(message.content, images: message.images.map { UserInput.Image.url($0) })
            case .assistant: return Chat.Message.assistant(message.content)
            }
        }
        let options = InferenceEngine.Options(maxTokens: settings.maxTokens, temperature: settings.temperature)
        let directory = models.directory(for: model)

        activeConversationID = conversationID
        status = .loadingModel
        isGenerating = true
        task = Task { [weak self] in
            await self?.run(conversationID: conversationID, placeholderID: placeholder.id,
                            modelID: model.id, directory: directory, isVision: model.supportsVision, history: history, options: options)
        }
    }

    private func run(conversationID: UUID, placeholderID: UUID, modelID: String, directory: URL, isVision: Bool,
                     history: [Chat.Message], options: InferenceEngine.Options) async {
        defer {
            task = nil
            isGenerating = false
            activeConversationID = nil
            isThinking = false
        }
        var raw = ""
        var lastFlush = Date.distantPast

        do {
            try await engine.load(modelID: modelID, directory: directory, vision: isVision)
            let activeBytes = await engine.activeMemoryBytes()
            let decision = booster.decision(modelGB: models.model(id: modelID)?.downloadSizeGB,
                                            mlxActiveBytes: activeBytes)
            await engine.setCacheLimit(bytes: decision.cacheLimitBytes)
            status = .generating
            var completion: GenerateCompletionInfo?
            let stream = try await engine.streamDetails(history, options: options)
            for try await event in stream {
                switch event {
                case .chunk(let text):
                    raw += text
                    if Date().timeIntervalSince(lastFlush) > 0.05 {
                        lastFlush = Date()
                        write(raw, placeholderID: placeholderID, in: conversationID, persist: false)
                    }
                case .info(let info):
                    completion = info
                default:
                    break
                }
            }
            let interrupted = Task.isCancelled
            lastMLXActiveBytes = await engine.activeMemoryBytes()
            // Token counts and times come from MLX's completion report, not from counting text pieces.
            if let completion {
                booster.record(tokens: completion.generationTokenCount,
                               generateSeconds: completion.generateTime,
                               promptSeconds: completion.promptTime)
            }
            write(raw, placeholderID: placeholderID, in: conversationID, persist: true, interrupted: interrupted)
            status = .idle
            if decision.mode.unloadsAfterReply {
                await engine.unload()
            }
            if !interrupted { Haptics.success() }
        } catch is CancellationError {
            write(raw, placeholderID: placeholderID, in: conversationID, persist: true, interrupted: true)
            status = .idle
        } catch {
            let message = error.localizedDescription
            store.update(conversationID) { conversation in
                guard let index = conversation.messages.firstIndex(where: { $0.id == placeholderID }) else { return }
                conversation.messages[index].errorText = message
                conversation.messages[index].text = ThinkingFilter.process(raw).visible
            }
            status = .failed(message)
            Haptics.error()
        }
    }

    private func write(_ raw: String, placeholderID: UUID, in conversationID: UUID,
                       persist: Bool, interrupted: Bool = false) {
        let result = ThinkingFilter.process(raw)
        isThinking = result.isThinking
        store.update(conversationID, persist: persist) { conversation in
            guard let index = conversation.messages.firstIndex(where: { $0.id == placeholderID }) else { return }
            conversation.messages[index].text = result.visible
            if interrupted { conversation.messages[index].wasInterrupted = true }
        }
    }

    private func appendError(_ message: String, in conversationID: UUID) {
        let record = ChatMessageRecord(role: .assistant, text: "", errorText: message)
        store.update(conversationID) { $0.messages.append(record) }
        Haptics.error()
    }
}
