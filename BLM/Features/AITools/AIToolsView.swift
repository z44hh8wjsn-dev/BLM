import SwiftUI
import UniformTypeIdentifiers

/// A reusable instruction. Each tool sends its instruction and the user's text to the selected local model.
struct AITool: Identifiable, Hashable {
    enum Category: String, CaseIterable {
        case writing = "Writing"
        case learning = "Learning"
        case productivity = "Productivity"
    }

    let id: String
    let title: String
    let category: Category
    let icon: String
    let instruction: String
    var optionLabel: String?
    var optionPlaceholder: String?
    var needsText = true
    var needsDocument = false

    static let all: [AITool] = [
        AITool(id: "rewrite", title: "Rewrite", category: .writing, icon: "pencil.line",
               instruction: "Rewrite the text below so it reads more clearly and naturally. Keep the meaning."),
        AITool(id: "grammar", title: "Improve grammar", category: .writing, icon: "textformat.abc",
               instruction: "Correct the grammar, spelling and punctuation of the text below. Return only the corrected text."),
        AITool(id: "summarize", title: "Summarize", category: .writing, icon: "text.alignleft",
               instruction: "Summarize the text below in one short paragraph, then list the three most important points."),
        AITool(id: "expand", title: "Expand text", category: .writing, icon: "arrow.up.left.and.arrow.down.right",
               instruction: "Expand the text below with more detail and a concrete example, keeping the same voice."),
        AITool(id: "tone", title: "Change tone", category: .writing, icon: "theatermasks",
               instruction: "Rewrite the text below in a {option} tone. Keep the meaning.",
               optionLabel: "Target tone", optionPlaceholder: "for example: friendly, formal, confident"),
        AITool(id: "translate", title: "Translate", category: .writing, icon: "globe",
               instruction: "Translate the text below into {option}. Return only the translation.",
               optionLabel: "Language", optionPlaceholder: "for example: Spanish"),
        AITool(id: "explain", title: "Explain", category: .writing, icon: "questionmark.bubble",
               instruction: "Explain the text below in plain language."),
        AITool(id: "proofread", title: "Proofread", category: .writing, icon: "checkmark.seal",
               instruction: "Proofread the text below. List each fix you made, then give the final text."),
        AITool(id: "eli5", title: "Explain like I’m five", category: .learning, icon: "face.smiling",
               instruction: "Explain the topic below as if I were five years old, using a simple everyday comparison."),
        AITool(id: "concept", title: "Explain a difficult concept", category: .learning, icon: "brain",
               instruction: "Explain the concept below step by step, define key terms, and give one worked example."),
        AITool(id: "notes", title: "Study notes", category: .learning, icon: "note.text",
               instruction: "Create concise study notes with headings and bullet points for the material below."),
        AITool(id: "quiz", title: "Create a quiz", category: .learning, icon: "list.bullet.clipboard",
               instruction: "Create a five-question multiple-choice quiz about the material below. Put the answers at the end."),
        AITool(id: "flashcards", title: "Flashcards", category: .learning, icon: "rectangle.on.rectangle",
               instruction: "Create ten flashcards from the material below. Format each as “Front — Back”."),
        AITool(id: "brainstorm", title: "Brainstorm ideas", category: .productivity, icon: "lightbulb",
               instruction: "Brainstorm ten distinct ideas about the topic below. One line each."),
        AITool(id: "outline", title: "Generate an outline", category: .productivity, icon: "list.number",
               instruction: "Create a structured outline with sections and sub-points for the topic below."),
        AITool(id: "keypoints", title: "Extract key points", category: .productivity, icon: "highlighter",
               instruction: "Extract the key points from the text below as a numbered list."),
        AITool(id: "organize", title: "Organize information", category: .productivity, icon: "square.grid.2x2",
               instruction: "Organize the information below into clear categories with short headings."),
        AITool(id: "docsummary", title: "Summarize a document", category: .productivity, icon: "doc.text.magnifyingglass",
               instruction: "Summarize the attached document: its purpose, main arguments, and conclusions.",
               needsText: false, needsDocument: true)
    ]
}

struct AIToolsView: View {
    @EnvironmentObject private var generation: GenerationService
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var router: AppRouter
    @State private var selected: AITool?

    var body: some View {
        AdaptiveScrollView(maxContentWidth: 1180) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(eyebrow: "Work with your text", title: "AI Tools",
                           subtitle: "Each tool runs your selected local model and opens the result as a conversation.")
                    .softAppear(delay: 0.03)
                ForEach(AITool.Category.allCases, id: \.self) { category in
                    let categoryIndex = AITool.Category.allCases.firstIndex(of: category) ?? 0
                    VStack(alignment: .leading, spacing: 12) {
                        Text(category.rawValue.uppercased())
                            .font(.system(size: 10, weight: .bold)).tracking(1.6)
                            .foregroundStyle(.white.opacity(0.42))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                            ForEach(AITool.all.filter { $0.category == category }) { tool in
                                Button { selected = tool } label: {
                                    GlassPanel(cornerRadius: 18, padding: 14) {
                                        HStack(spacing: 12) {
                                            Image(systemName: tool.icon)
                                                .font(.system(size: 16, weight: .medium))
                                                .foregroundStyle(.tint)
                                                .frame(width: 34, height: 34)
                                                .background(.tint.opacity(0.12), in: Circle())
                                            Text(tool.title).font(.system(size: 13, weight: .semibold))
                                                .multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .buttonStyle(PressableButtonStyle())
                            }
                        }
                    }
                    .softAppear(delay: 0.10 + Double(categoryIndex) * 0.07, distance: 12)
                }
            }
        }
        .sheet(item: $selected) { tool in
            ToolRunnerSheet(tool: tool) { conversationID in
                router.openConversation(conversationID)
            }
            .presentationDetents([.large])
        }
    }
}

struct ToolRunnerSheet: View {
    let tool: AITool
    let onOpen: (UUID) -> Void

    @EnvironmentObject private var generation: GenerationService
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var models: ModelManager
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var option = ""
    @State private var attachment: AttachedDocument?
    @State private var showImporter = false
    @State private var errorMessage: String?

    private var canRun: Bool {
        let hasText = !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasOption = tool.optionLabel == nil || !option.trimmingCharacters(in: .whitespaces).isEmpty
        let hasSource = tool.needsDocument ? attachment != nil : true
        return hasOption && hasSource && (hasText || !tool.needsText || attachment != nil)
    }

    var body: some View {
        NavigationStack {
            AdaptiveScrollView(maxContentWidth: 980) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tool.instruction.replacingOccurrences(of: " {option}", with: ""))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                    if let label = tool.optionLabel {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(label).font(.system(size: 12, weight: .semibold))
                            TextField(tool.optionPlaceholder ?? "", text: $option)
                                .padding(12)
                                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    if tool.needsText {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Text").font(.system(size: 12, weight: .semibold))
                            TextEditor(text: $input)
                                .frame(minHeight: 200)
                                .scrollContentBackground(.hidden)
                                .padding(10)
                                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    if tool.needsDocument || tool.needsText {
                        documentRow
                    }
                    Text("Runs on this iPad with \(models.selectedModel?.name ?? "no model selected").")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(tool.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Run") { run() }.disabled(!canRun || generation.isGenerating)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: DocumentExtractor.importTypes) { result in
                if case .success(let url) = result {
                    Task { do { attachment = try await DocumentExtractor.extract(from: url) }
                    catch { errorMessage = error.localizedDescription } }
                }
            }
            .alert("Couldn’t attach file", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
        .preferredColorScheme(.dark)
    }

    private var documentRow: some View {
        HStack {
            if let attachment {
                Label(attachment.name, systemImage: "doc.text").font(.system(size: 12)).lineLimit(1)
                Spacer()
                Button("Remove") { self.attachment = nil }.font(.system(size: 12))
            } else {
                Button { showImporter = true } label: {
                    Label("Attach PDF, TXT, or Markdown", systemImage: "paperclip").font(.system(size: 12, weight: .semibold))
                }
                Spacer()
            }
        }
    }

    private func run() {
        var instruction = tool.instruction
        if tool.optionLabel != nil {
            instruction = instruction.replacingOccurrences(of: "{option}", with: option.trimmingCharacters(in: .whitespaces))
        }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = text.isEmpty ? instruction : "\(instruction)\n\n\(text)"

        let id = store.create(modelID: models.selectedModelID)
        store.rename(id, to: tool.title)
        let documents = attachment.map { [$0] } ?? []
        generation.send(prompt, attachments: documents, in: id)
        Haptics.tap()
        dismiss()
        onOpen(id)
    }
}
