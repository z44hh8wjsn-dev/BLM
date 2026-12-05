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

    private var task: Task<Void, Never>?
    private let store: ConversationStore
    private let models: ModelManager
    private let settings: AppSettings
    private let engine: InferenceEngine

    init(store: ConversationStore, models: ModelManager, settings: AppSettings, engine: InferenceEngine) {
        self.store = store
        self.models = models
        self.settings = settings
        self.engine = engine
    }

    func send(_ text: String, attachments: [AttachedDocument], in conversationID: UUID) {
        guard !isGenerating, store.conversation(conversationID) != nil else { return }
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

        let history = PromptBuilder.history(
            for: Array(conversation.messages.dropLast()),
            system: settings.systemInstructions.replacingOccurrences(of: "{model}", with: model.name),
            characterBudget: settings.contextBudget,
            visionEnabled: model.supportsVision)
        let options = InferenceEngine.Options(maxTokens: settings.maxTokens, temperature: settings.temperature)
        let directory = models.directory(for: model)

        activeConversationID = conversationID
        status = .loadingModel
        isGenerating = true
        task = Task { [weak self] in
            await self?.run(conversationID: conversationID, placeholderID: placeholder.id,
                            modelID: model.id, directory: directory, isVision: model.supportsVision,
                            format: model.sourceFormat ?? "MLX",
                            ggufPrompt: PromptBuilder.ggufPrompt(
                                for: Array(conversation.messages.dropLast()),
                                system: settings.systemInstructions.replacingOccurrences(of: "{model}", with: model.name),
                                characterBudget: settings.contextBudget),
                            history: history, options: options)
        }
    }

    private func run(conversationID: UUID, placeholderID: UUID, modelID: String, directory: URL, isVision: Bool,
                     format: String, ggufPrompt: String,
                     history: [PromptBuilder.Message], options: InferenceEngine.Options) async {
        defer {
            task = nil
            isGenerating = false
            activeConversationID = nil
            isThinking = false
        }
        var raw = ""
        var lastFlush = Date.distantPast

        do {
            try await engine.load(modelID: modelID, directory: directory, vision: isVision, format: format)
            status = .generating
            let stream: AsyncThrowingStream<String, Error>
            if format.uppercased() == "GGUF" {
                stream = try await engine.streamGGUF(ggufPrompt, options: options)
            } else {
                // MLX boundary: translate the dependency-free transcript into MLX chat messages.
                let chatHistory: [Chat.Message] = history.map { message in
                    switch message.role {
                    case .system: return Chat.Message.system(message.content)
                    case .user: return Chat.Message.user(message.content, images: message.images.map { UserInput.Image.url($0) })
                    case .assistant: return Chat.Message.assistant(message.content)
                    }
                }
                stream = try await engine.stream(chatHistory, options: options)
            }
            for try await chunk in stream {
                raw += chunk
                if Date().timeIntervalSince(lastFlush) > 0.05 {
                    lastFlush = Date()
                    write(raw, placeholderID: placeholderID, in: conversationID, persist: false)
                }
            }
            let interrupted = Task.isCancelled
            write(raw, placeholderID: placeholderID, in: conversationID, persist: true, interrupted: interrupted)
            status = .idle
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
