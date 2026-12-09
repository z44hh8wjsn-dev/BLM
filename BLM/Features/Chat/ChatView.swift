import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var generation: GenerationService
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agent: AgentSettings

    @State private var draft = ""
    @State private var showAttachMenu = false
    @State private var showPhotoPicker = false
    @State private var pickedPhotoData: Data?
    @State private var showMentionMenu = false
    @State private var analyzingImage = false
    @State private var attachments: [AttachedDocument] = []
    @State private var extractionStatus: String?
    @State private var showImporter = false
    @State private var showModelPicker = false
    @State private var errorMessage: String?
    @FocusState private var composerFocused: Bool

    private var conversation: Conversation? {
        router.conversationID.flatMap { store.conversation($0) }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if models.selectedModel.map({ models.isInstalled($0) }) != true {
                noModelBanner
            }
            Group {
                if let conversation, !conversation.messages.isEmpty {
                    transcript(conversation)
                } else {
                    emptyState
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The composer is a safe-area inset so it stays above the home indicator and keyboard
        // in both orientations, including smaller Stage Manager windows.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composer
        }
        .overlay(alignment: .bottom) {
            EdgeGlow(edge: .bottom, isActive: true)
                .frame(height: 84)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            EdgeGlow(edge: .top, isActive: true)
                .frame(height: 62)
                .ignoresSafeArea(edges: .top)
        }
        .onChange(of: generation.isGenerating) { _, running in
            if !running { analyzingImage = false }
        }
        .onAppear { loadPendingShortcutMessage() }
        .onChange(of: router.pendingShortcutMessage) { _, _ in loadPendingShortcutMessage() }
        .sheet(isPresented: $showModelPicker) {
            ModelPickerSheet().environmentObject(models)
                .presentationDetents([.medium, .large])
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: DocumentExtractor.importTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task { await importFiles(urls) }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .alert("Couldn’t attach file", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func importFiles(_ urls: [URL]) async {
        for url in urls {
            let isImage = DocumentExtractor.imageExtensions.contains(url.pathExtension.lowercased())
            extractionStatus = (isImage ? "Analyzing " : "Reading ") + url.lastPathComponent
            do {
                let document = try await DocumentExtractor.extract(from: url) { status in
                    Task { @MainActor in extractionStatus = status }
                }
                attachments.append(document)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        extractionStatus = nil
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(conversation?.title ?? "New conversation")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(router.conversationID == nil ? "Starts a new chat" : "Saved on this iPad")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            Button { showModelPicker = true } label: {
                HStack(spacing: 8) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(models.selectedModel?.name ?? "Choose a model")
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).opacity(0.5)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background {
                    Capsule().fill(Color.white.opacity(0.035))
                        .liquidGlass(in: Capsule(), interactive: true)
                }
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.30), .white.opacity(0.045)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                }
            }
            .buttonStyle(PressableButtonStyle())

            if let conversation, !conversation.messages.isEmpty {
                Menu {
                    Button(role: .destructive) {
                        store.clearMessages(conversation.id)
                    } label: { Label("Clear conversation", systemImage: "trash") }
                    Button {
                        if let branchID = store.branch(conversation.id) {
                            router.openConversation(branchID)
                        }
                    } label: { Label("Branch conversation", systemImage: "arrow.triangle.branch") }
                    Button {
                        router.startNewConversation()
                    } label: { Label("New conversation", systemImage: "square.and.pencil") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 20)).foregroundStyle(.white.opacity(0.7))
                        .padding(.leading, 8)
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
    }

    private var statusColor: Color {
        switch generation.status {
        case .idle: return Palette.frost
        case .loadingModel, .generating: return Palette.silver
        case .failed: return .red
        }
    }

    private var noModelBanner: some View {
        Button { router.section = .models } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white.opacity(0.7))
                Text("No model is installed. Download one in Models to start chatting.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).opacity(0.5)
            }
            .padding(12)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 6)
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 14) {
                Image(systemName: "sparkle")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white)
                Text("What can I help with?")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Spacer(minLength: 0)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    suggestionPill("Explain a concept", "book.closed")
                    suggestionPill("Brainstorm ideas", "lightbulb")
                    suggestionPill("Write or edit", "pencil.line")
                    suggestionPill("Summarize a document", "doc.text")
                }
                .padding(.horizontal, 16)
            }
            Text("Replies are generated on this iPad. Attached documents are read on this iPad too.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                .multilineTextAlignment(.center)
                .padding(.top, 10).padding(.horizontal, 16)
            Spacer(minLength: 16)
        }
        .frame(maxWidth: .infinity)
    }

    private func suggestionPill(_ title: String, _ icon: String) -> some View {
        Button {
            draft = title
            composerFocused = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13))
                Text(title).font(.system(size: 14, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .adaptiveGlassButtonStyle()
        .buttonBorderShape(.capsule)
    }

    private func transcript(_ conversation: Conversation) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(conversation.messages) { message in
                        MessageRow(
                            message: message,
                            isStreaming: generation.isGenerating
                                && generation.activeConversationID == conversation.id
                                && message.id == conversation.messages.last?.id,
                            isThinking: generation.isThinking,
                            isAnalyzing: analyzingImage,
                            onRegenerate: { generation.regenerate(in: conversation.id) }
                        )
                        .id(message.id)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .opacity))
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: conversation.messages.count)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: conversation.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: conversation.messages.last?.text) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    // MARK: - Composer

    private var modelName: String {
        models.selectedModel?.name ?? "a model"
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if attachments.contains(where: { $0.kind == "Image" }), !(models.selectedModel?.supportsVision ?? false) {
                Label("This model can’t see images. BLM will use only the text read from them. Choose a vision model in Models to ask about the picture.",
                      systemImage: "eye.slash")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .padding(.horizontal, 6)
            }
            if let status = extractionStatus {
                Label(status, systemImage: "doc.text.magnifyingglass")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .padding(.horizontal, 6)
            }
            if !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments, id: \.name) { document in
                            attachmentChip(document)
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if agent.isEnabled {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { showMentionMenu.toggle() }
                    } label: {
                        Text("@")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 34, height: 30)
                    }
                    .adaptiveGlassButtonStyle()
                    .buttonBorderShape(.roundedRectangle)
                    Text("Agent mode").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    Spacer()
                }
                .padding(.horizontal, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            HStack(alignment: .center, spacing: 4) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { showAttachMenu.toggle() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 40, height: 40)
                        .frame(minWidth: 64, minHeight: 64)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())

                TextField("Ask \(modelName)", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.system(size: 17))
                    .tint(settings.accent.color)
                    .focused($composerFocused)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button { router.section = .voice } label: {
                    Image(systemName: "mic")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(PressableButtonStyle())

                Button(action: sendButtonAction) {
                    Image(systemName: generation.isGenerating ? "stop.fill" : (canSend ? "arrow.up" : "waveform"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(
                            settings.accent.color.opacity(canSend || generation.isGenerating ? 1 : 0.35),
                            in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableButtonStyle())
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .liquidGlass(cornerRadius: 30, interactive: true)

            if case .failed(let message) = generation.status {
                Text(message).font(.system(size: 11)).foregroundStyle(.red.opacity(0.9)).lineLimit(2)
                    .padding(.horizontal, 14)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottomLeading) {
            if showAttachMenu {
                attachMenu
                    .padding(.leading, 28)
                    .padding(.bottom, 92)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if showMentionMenu && agent.isEnabled {
                mentionMenu
                    .padding(.leading, 28)
                    .padding(.bottom, 130)
            }
        }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPickerSheet(data: $pickedPhotoData)
        }
        .onChange(of: pickedPhotoData) { _, data in
            guard let data else { return }
            pickedPhotoData = nil
            Task { await importPhoto(data) }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: attachments.count)
    }

    private func attachmentChip(_ document: AttachedDocument) -> some View {
        let labels: String = document.imageLabels.map { $0.prefix(3).joined(separator: ", ") + " · " } ?? ""
        let kind: String = document.kind.map { $0 + " · " } ?? ""
        let size: String = ByteCountFormatter.string(fromByteCount: document.sizeBytes, countStyle: .file)
        let truncated: String = document.wasTruncated ? " · truncated" : ""
        return HStack(spacing: 8) {
            Image(systemName: DocumentExtractor.symbol(for: document.kind))
                .foregroundStyle(settings.accent.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(document.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Text(labels + kind + size + truncated)
                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45))
            }
            Button {
                attachments.removeAll { $0.name == document.name }
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background {
            Capsule().fill(Color.white.opacity(0.035))
                .liquidGlass(in: Capsule())
        }
        .overlay {
            Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.7)
        }
    }

    private var attachMenu: some View {
        HStack(spacing: 22) {
            attachTile("Photos", "photo") {
                showAttachMenu = false
                showPhotoPicker = true
            }
            attachTile("Files", "folder") {
                showAttachMenu = false
                showImporter = true
            }
            attachTile("Web search", "globe") {
                showAttachMenu = false
                let current = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                draft = current.isEmpty ? "/web " : "/web " + current
                composerFocused = true
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .liquidGlass(cornerRadius: 26)
        .transition(.scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity))
    }

    private func attachTile(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(.white.opacity(0.08), in: Circle())
                Text(title).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .buttonStyle(PressableButtonStyle())
    }

    /// Mention handles are the model name in lower case with no spaces or punctuation, such as "gemma".
    private func mentionHandle(_ model: ModelDefinition) -> String {
        model.name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func mentionedModel(in text: String) -> ModelDefinition? {
        let lower = text.lowercased()
        return models.models.first { model in
            models.isInstalled(model) && lower.contains("@" + mentionHandle(model))
        }
    }

    private func insertMention(_ token: String) {
        let separator = draft.isEmpty || draft.hasSuffix(" ") ? "" : " "
        draft += separator + token + " "
        showMentionMenu = false
        composerFocused = true
    }

    private var mentionMenu: some View {
        let installed = models.models.filter { models.isInstalled($0) }
        return VStack(alignment: .leading, spacing: 2) {
            Text("Direct a message").font(.system(size: 10, weight: .bold)).tracking(1.4)
                .foregroundStyle(.white.opacity(0.45)).padding(.horizontal, 8).padding(.top, 4)
            mentionRow("@everyone", "All agent models")
            ForEach(installed) { model in
                mentionRow("@" + mentionHandle(model), agent.role(for: model.id).title)
            }
        }
        .padding(8)
        .frame(width: 260)
        .liquidGlass(cornerRadius: 22)
        .transition(.scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity))
    }

    private func mentionRow(_ token: String, _ detail: String) -> some View {
        Button { insertMention(token) } label: {
            HStack {
                Text(token).font(.system(size: 15, weight: .medium))
                Spacer()
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func loadPendingShortcutMessage() {
        guard let message = router.pendingShortcutMessage else { return }
        router.pendingShortcutMessage = nil
        draft = message
        composerFocused = true
    }

    /// Loads a photo from the Photos picker into a temporary file, then runs the same extraction as Files.
    private func importPhoto(_ data: Data) async {
        extractionStatus = "Analyzing photo"
        defer { extractionStatus = nil }
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
            try data.write(to: url, options: .atomic)
            defer { try? FileManager.default.removeItem(at: url) }
            attachments.append(try await DocumentExtractor.extract(from: url))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// With no text or attachment, the send button opens voice mode, as in the reference app.
    private func sendButtonAction() {
        if generation.isGenerating || canSend {
            primaryAction()
        } else {
            router.section = .voice
        }
    }

    private func primaryAction() {
        if generation.isGenerating {
            generation.stop()
            return
        }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: UUID
        if let existing = router.conversationID {
            id = existing
        } else {
            id = store.create(modelID: models.selectedModelID)
            router.conversationID = id
        }
        let prompt = text.isEmpty ? "Summarize the attached document." : text
        // In agent mode, a mention directs this message to that model.
        if agent.isEnabled, let target = mentionedModel(in: prompt) {
            models.selectedModelID = target.id
        }
        analyzingImage = attachments.contains { $0.kind == "Image" }
        generation.send(prompt, attachments: attachments, in: id)
        draft = ""
        attachments = []
        composerFocused = false
    }
}

// MARK: - Message row

struct MessageRow: View {
    let message: ChatMessageRecord
    let isStreaming: Bool
    let isThinking: Bool
    let isAnalyzing: Bool
    let onRegenerate: () -> Void

    @EnvironmentObject private var settings: AppSettings
    @State private var copied = false
    @State private var showExport = false
    @State private var exportBody = ""

    var body: some View {
        if message.role == .user {
            HStack(alignment: .top) {
                Spacer(minLength: 90)
                VStack(alignment: .trailing, spacing: 8) {
                    if !message.attachments.isEmpty {
                        ForEach(message.attachments, id: \.name) { document in
                            Label(document.name, systemImage: "doc.text")
                                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    if !message.text.isEmpty {
                        Text(message.text)
                            .font(.system(size: 15)).lineSpacing(4)
                            .foregroundStyle(.white.opacity(0.92))
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(settings.accent.color.opacity(0.105))
                        .liquidGlass(cornerRadius: 18)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.27), settings.accent.color.opacity(0.20), .white.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.8
                        )
                }
                .shadow(color: settings.accent.color.opacity(0.08), radius: 12, x: 0, y: 5)
                .contextMenu { copyButton }
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: message.errorText == nil ? "sparkles" : "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(message.errorText == nil ? settings.accent.color : .red)
                    .frame(width: 30, height: 30)
                    .background((message.errorText == nil ? settings.accent.color : Color.red).opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 10) {
                    if let error = message.errorText {
                        Text(error).font(.system(size: 13)).foregroundStyle(.red.opacity(0.9))
                            .textSelection(.enabled)
                        Button(action: onRegenerate) {
                            Label("Try again", systemImage: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(PressableButtonStyle())
                    } else if message.text.isEmpty && isStreaming {
                        TypingIndicator(isThinking: isThinking, isAnalyzing: isAnalyzing)
                    } else {
                        MarkdownText(source: message.text)
                            .contextMenu {
                                Button {
                                    exportBody = message.text
                                    showExport = true
                                } label: {
                                    Label("Export reply", systemImage: "square.and.arrow.up")
                                }
                            }
                            .sheet(isPresented: $showExport) {
                                ExportSheet(text: exportBody, title: "BLM reply")
                            }
                        if message.wasInterrupted {
                            Label("Stopped", systemImage: "stop.circle").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                        }
                        if !isStreaming && !message.text.isEmpty {
                            HStack(spacing: 14) {
                                copyButton
                                Button(action: onRegenerate) {
                                    Label("Regenerate", systemImage: "arrow.clockwise")
                                }
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white.opacity(0.025))
                        .liquidGlass(cornerRadius: 18)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.24), .white.opacity(0.045)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                }
                Spacer(minLength: 40)
            }
        }
    }

    private var copyButton: some View {
        Button {
            UIPasteboard.general.string = message.text
            Haptics.success()
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.2)); copied = false }
        } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
        }
    }
}

/// Three quiet dots that breathe in turn. No bounce. Motion is off when Reduce Motion is on.
/// Gemini-style wave dots in front of the label. Shows "Analyzing image" while an image is processed,
/// "Thinking" while the model prepares a reply, and only the dots while text streams in.
struct TypingIndicator: View {
    let isThinking: Bool
    let isAnalyzing: Bool

    var body: some View {
        HStack(spacing: 10) {
            WaveDots()
            if isAnalyzing {
                label("Analyzing image")
            } else if isThinking {
                label("Thinking")
            }
        }
        .padding(.vertical, 4)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondaryText)
    }
}

// MARK: - Model picker

struct ModelPickerSheet: View {
    @EnvironmentObject private var models: ModelManager
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        NavigationStack {
            List {
                let installed = models.models.filter { models.isInstalled($0) }
                if installed.isEmpty {
                    ContentUnavailableView("No models installed", systemImage: "square.stack.3d.up",
                                           description: Text("Download a model in the Models section first."))
                } else {
                    ForEach(installed) { model in
                        Button {
                            models.selectedModelID = model.id
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(model.name).foregroundStyle(.primary)
                                    Text("\(model.parameterCount) · \(model.quantization) · \(model.sizeLabel)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if models.selectedModelID == model.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
                Button("Manage models") {
                    dismiss()
                    router.section = .models
                }
            }
            .navigationTitle("Choose a model")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}
