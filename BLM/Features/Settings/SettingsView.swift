import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var onboarding: OnboardingState

    @State private var confirmClearChats = false
    @State private var confirmDeleteModels = false
    @State private var freeBytes: Int64 = DeviceProfile.current().freeStorageBytes

    var body: some View {
        NavigationStack {
            Form {
                Section("Getting started") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Guided walkthrough")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Review model setup, chat, voice, Agent Mode, and privacy basics.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        onboarding.startWalkthrough()
                    } label: {
                        Label("Replay guided walkthrough", systemImage: "play.rectangle")
                    }
                    Button("Show device selection again") {
                        onboarding.reset()
                    }
                }
                Section("Appearance") {
                    Picker("Mode", selection: $settings.appearance) {
                        ForEach(AppSettings.Appearance.allCases) { Text($0.label).tag($0) }
                    }
                    HStack {
                        Text("Accent")
                        Spacer()
                        ForEach(AppSettings.Accent.allCases) { accent in
                            accentButton(for: accent)
                        }
                    }
                    Toggle("Reduce animations", isOn: $settings.reduceAnimations)
                }

                Section {
                    Picker("Assistant style", selection: $settings.persona) {
                        ForEach(AppSettings.Persona.allCases) { persona in
                            Text(persona.title).tag(persona)
                        }
                    }
                    Toggle("Use my local memory notes", isOn: $settings.memoryEnabled)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Memory notes")
                        TextEditor(text: $settings.memoryNotes)
                            .frame(minHeight: 90)
                            .font(.system(size: 13))
                    }
                    Text("Only notes you write here are included in future chats. They stay on this iPad, are optional, and can be edited or cleared at any time.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Button("Clear memory notes", role: .destructive) { settings.memoryNotes = "" }
                } header: {
                    Text("Personalization and memory")
                }

                Section {
                    Picker("Default model", selection: $models.selectedModelID) {
                        ForEach(models.models.filter { models.isInstalled($0) }) { model in
                            Text(model.name).tag(model.id)
                        }
                        if models.installedIDs.isEmpty {
                            Text("None installed").tag(models.selectedModelID)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(String(format: "%.2f", settings.temperature)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.temperature, in: 0...1.2, step: 0.05)
                    }
                    Stepper("Maximum reply length: \(settings.maxTokens) tokens", value: $settings.maxTokens, in: 128...4096, step: 128)
                    Stepper("History budget: \(settings.contextBudget.formatted()) characters", value: $settings.contextBudget, in: 2000...16000, step: 1000)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("System instructions")
                        TextEditor(text: $settings.systemInstructions)
                            .frame(minHeight: 90)
                            .font(.system(size: 13))
                    }
                } header: {
                    Text("AI")
                } footer: {
                    Text("Longer history and replies need more memory. On 6 GB iPads, keep these near the defaults if replies slow down or fail.")
                }

                Section {
                    Toggle("Allow AI to control BLM", isOn: $settings.aiAppControlEnabled)
                    Toggle("Keep screen awake during AI tasks", isOn: $settings.keepScreenAwakeDuringAIWork)
                    Toggle("Automatically offload models after replies", isOn: $settings.autoOffloadModels)
                } header: {
                    Text("AI automation")
                } footer: {
                    Text("AI control is limited to BLM navigation and selected non-destructive settings. Auto offload frees model memory after each reply; the next request loads the selected model again.")
                }

                Section {
                    Toggle("Local-only mode", isOn: $settings.localOnly)
                    LabeledContent("Downloads saved to", value: "App storage on this iPad")
                    LabeledContent("Models use", value: ByteCountFormatter.string(fromByteCount: models.totalInstalledBytes, countStyle: .file))
                    LabeledContent("Free storage", value: ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file))
                    Button("Delete all downloaded models", role: .destructive) { confirmDeleteModels = true }
                } header: {
                    Text("Downloads and storage")
                } footer: {
                    Text("Local-only mode blocks model downloads. Chats and replies never leave the device in either mode.")
                }

                Section {
                    Text("Replies are generated on this iPad with the model you select. Conversations are stored in this app’s private storage and are not uploaded.")
                    Text("Network use: model downloads contact huggingface.co. Web search sends the search phrase to DuckDuckGo when you use /web (and is blocked in Local-only mode). Voice recognition uses Apple’s speech service only when on-device recognition is unavailable for your language.")
                        .font(.system(size: 12))
                    Button("Clear all conversations", role: .destructive) { confirmClearChats = true }
                } header: {
                    Text("Privacy")
                }

                Section("Preview and feedback") {
                    Text("BLM is an early preview. Bugs, crashes, missing features, and unexpected results are possible. Keep backups of important work and report problems as soon as you encounter them.")
                        .font(.system(size: 13))
                    Link(destination: URL(string: "https://github.com/z44hh8wjsn-dev/BLM/issues/new?template=bug_report.md")!) {
                        Label("Report a bug", systemImage: "ladybug")
                    }
                }

                Section {
                    LabeledContent("Version", value: Self.version)
                    LabeledContent("Build", value: Self.build)
                    NavigationLink("Open-source licenses") { LicensesView() }
                    Text("BLM is an independent app. It is not affiliated with Apple, Hugging Face, Meta, Google, Alibaba, or the authors of the models it downloads.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                } header: {
                    Text("About BLM")
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Settings")
            .onAppear { freeBytes = DeviceProfile.current().freeStorageBytes }
            .confirmationDialog("Clear all conversations?", isPresented: $confirmClearChats, titleVisibility: .visible) {
                Button("Clear all", role: .destructive) { store.deleteAll() }
            } message: { Text("This permanently removes every saved conversation on this iPad.") }
            .confirmationDialog("Delete all downloaded models?", isPresented: $confirmDeleteModels, titleVisibility: .visible) {
                Button("Delete all models", role: .destructive) { models.deleteAllBuiltInDownloads() }
            } message: { Text("You can download them again later. Imported models are kept.") }
        }
    }

    private func accentButton(for accent: AppSettings.Accent) -> some View {
        Button {
            selectAccent(accent)
        } label: {
            Circle()
                .fill(accent.color)
                .frame(width: 26, height: 26)
                .overlay {
                    Circle().strokeBorder(.white, lineWidth: settings.accent == accent ? 2.5 : 0)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(accent.id) accent")
        .accessibilityAddTraits(settings.accent == accent ? .isSelected : [])
    }

    private func selectAccent(_ accent: AppSettings.Accent) {
        withAnimation(.spring(response: 0.3)) {
            settings.accent = accent
        }
        Haptics.tap()
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
}

struct LicensesView: View {
    private let entries: [(String, String)] = [
        ("MLX Swift", "MIT License · github.com/ml-explore/mlx-swift"),
        ("MLX Swift LM", "MIT License · github.com/ml-explore/mlx-swift-lm"),
        ("swift-huggingface", "Apache 2.0 · github.com/huggingface/swift-huggingface"),
        ("swift-transformers", "Apache 2.0 · github.com/huggingface/swift-transformers"),
        ("ZIPFoundation", "MIT License · github.com/weichsel/ZIPFoundation"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(entries, id: \.0) { name, detail in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.system(size: 14, weight: .semibold))
                        Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Verify each package’s license file in the resolved source before shipping. Model licenses are listed on each model’s page.")
            }
        }
        .navigationTitle("Licenses")
    }
}
