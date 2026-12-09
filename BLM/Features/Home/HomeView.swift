import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var generation: GenerationService
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var onboarding: OnboardingState
    @State private var device = DeviceProfile.current()

    var body: some View {
        AdaptiveScrollView(maxContentWidth: 1240) {
            VStack(alignment: .leading, spacing: 18) {
                header.softAppear(delay: 0.03, distance: 14)
                newConversationButton.softAppear(delay: 0.10, distance: 12)
                betaNotice.softAppear(delay: 0.16, distance: 10)
                gettingStartedCard
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 18) {
                        leftColumn
                            .frame(maxWidth: .infinity)
                            .softAppear(delay: 0.22, distance: 12)
                        rightColumn
                            .frame(width: 330)
                            .softAppear(delay: 0.28, distance: 12)
                    }
                    VStack(spacing: 18) {
                        leftColumn.softAppear(delay: 0.22, distance: 12)
                        rightColumn.softAppear(delay: 0.28, distance: 12)
                    }
                }
            }
        }
        .background(Color.clear)
        .onAppear { device = DeviceProfile.current() }
    }


    private var selectedModelReady: Bool {
        guard let selected = models.selectedModel else { return false }
        return models.isInstalled(selected) && selected.isRunnableHere
    }

    private var hasStartedChat: Bool {
        store.conversations.contains { conversation in
            conversation.messages.contains { $0.role == .user }
        }
    }

    private var completedSetupSteps: Int {
        (selectedModelReady ? 1 : 0) + (hasStartedChat ? 1 : 0)
    }

    @ViewBuilder
    private var gettingStartedCard: some View {
        if !selectedModelReady || !hasStartedChat {
            GlassPanel {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("GETTING STARTED")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(1.5)
                                .foregroundStyle(.white.opacity(0.52))
                            Text("Your first two steps")
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        Text("\(completedSetupSteps)/2")
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.78))
                    }

                    ProgressView(value: Double(completedSetupSteps), total: 2)
                        .tint(settings.accent.color)

                    checklistRow(
                        title: "Install and select a model",
                        detail: "Choose a model marked runnable for this build.",
                        complete: selectedModelReady,
                        symbol: "square.stack.3d.up"
                    ) {
                        router.select(.models)
                    }
                    checklistRow(
                        title: "Start your first conversation",
                        detail: "Ask a question with your installed model.",
                        complete: hasStartedChat,
                        enabled: selectedModelReady,
                        symbol: "bubble.left.and.text.bubble.right"
                    ) {
                        router.startNewConversation()
                    }

                    Button {
                        onboarding.startWalkthrough()
                    } label: {
                        Label("Open the guided walkthrough", systemImage: "play.circle")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .softAppear(delay: 0.20, distance: 10)
        }
    }

    private func checklistRow(
        title: String,
        detail: String,
        complete: Bool,
        enabled: Bool = true,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: complete ? "checkmark.circle.fill" : symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(complete ? Color.white : settings.accent.color)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.50))
                }
                Spacer(minLength: 0)
                Image(systemName: complete ? "checkmark" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.52))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(complete || !enabled)
    }

    private var betaNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text("Early preview")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("BETA")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.10), in: Capsule())
            }
            .foregroundStyle(.white.opacity(0.9))

            Text("BLM is still in active development. Bugs, crashes, missing features, and unexpected results are possible. Save important work elsewhere while testing.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)

            Link(destination: URL(string: "https://github.com/z44hh8wjsn-dev/BLM/issues/new?template=bug_report.md")!) {
                Label("Report a bug immediately", systemImage: "ladybug")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(.white.opacity(0.10), in: Capsule())
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.035))
                .liquidGlass(cornerRadius: 16)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.28), .white.opacity(0.045)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        }
    }

    private var leftColumn: some View {
        VStack(spacing: 18) {
                        recentConversations
                        quickTools
        }
    }

    private var rightColumn: some View {
        VStack(spacing: 18) {
                        modelCard
                        voiceShortcut
                        deviceCard
                    }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            AssistantOrb(mode: generation.isGenerating ? .working : .idle, size: 88, accent: settings.accent.color)
                .frame(width: 130, height: 130)
            VStack(alignment: .leading, spacing: 6) {
                Text(greeting)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                Text("How can BLM help today?")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Your models run on this iPad. Conversations stay on this iPad too.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.48))
            }
            Spacer()
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Good night"
        }
    }

    private var newConversationButton: some View {
        Button {
            Haptics.tap()
            router.startNewConversation()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.and.pencil").font(.system(size: 17, weight: .semibold))
                Text("New conversation").font(.system(size: 16, weight: .semibold))
                Spacer()
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 22).padding(.vertical, 18)
            .background(LinearGradient(colors: [.white, settings.accent.color], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var recentConversations: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Recent conversations")
                if store.recent.isEmpty {
                    Text("Nothing yet. Start a conversation and it will appear here.")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.45))
                } else {
                    ForEach(store.recent.prefix(4)) { conversation in
                        Button { router.openConversation(conversation.id) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(conversation.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Text(conversation.preview).font(.system(size: 12)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var quickTools: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Quick tools")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    quickTool("Summarize", "text.alignleft", "summarize")
                    quickTool("Explain", "lightbulb", "explain")
                    quickTool("Brainstorm", "sparkles", "brainstorm")
                    quickTool("Rewrite", "pencil.line", "rewrite")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func quickTool(_ title: String, _ icon: String, _ id: String) -> some View {
        Button {
            router.section = .tools
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(settings.accent.color).frame(width: 22)
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .padding(12)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.025))
                    .liquidGlass(cornerRadius: 14, interactive: true)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.7)
            }
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var modelCard: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                sectionLabel("Active model")
                if let model = models.selectedModel {
                    Text(model.name).font(.system(size: 16, weight: .bold, design: .rounded))
                    Text(models.isInstalled(model) ? "Installed · \(model.quantization) · \(model.parameterCount)" : "Not installed yet")
                        .font(.system(size: 12))
                        .foregroundStyle(models.isInstalled(model) ? Color.white : Color.white.opacity(0.45))
                } else {
                    Text("No model selected").font(.system(size: 14))
                }
                Text("\(models.models.filter { models.isInstalled($0) }.count) installed · \(ByteCountFormatter.string(fromByteCount: models.totalInstalledBytes, countStyle: .file)) used")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                Button { router.section = .models } label: {
                    Label("Manage models", systemImage: "arrow.down.circle")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressableButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var voiceShortcut: some View {
        Button { router.section = .voice } label: {
            GlassPanel {
                HStack(spacing: 14) {
                    Image(systemName: "waveform").font(.system(size: 22)).foregroundStyle(settings.accent.color)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Voice conversation").font(.system(size: 14, weight: .semibold))
                        Text("Speak to BLM and hear the reply").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.35))
                }
            }
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var deviceCard: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("This iPad")
                infoRow("Device", device.machineIdentifier)
                infoRow("Memory", String(format: "%.0f GB RAM", device.physicalMemoryGB.rounded()))
                infoRow("System", device.systemVersion)
                infoRow("Free storage", ByteCountFormatter.string(fromByteCount: device.freeStorageBytes, countStyle: .file))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold)).tracking(1.6)
            .foregroundStyle(.white.opacity(0.42))
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium)).lineLimit(1)
        }
    }
}

/// Subtle scale-down on press, using a spring. Shared by buttons across the app.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 56, minHeight: 56)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
