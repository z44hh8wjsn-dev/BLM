import SwiftUI

/// Agent Chat: a dedicated workspace where the Leader coordinates the Builders. Separate from regular chat.
struct AgentChatView: View {
    @EnvironmentObject private var agent: AgentSettings
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var chats: AgentChatStore
    @EnvironmentObject private var orchestrator: AgentOrchestrator
    @EnvironmentObject private var router: AppRouter

    @State private var draft = ""
    @State private var showTeam = false
    @State private var renaming: AgentConversation?
    @State private var renameText = ""
    @State private var confirmDelete = false
    @FocusState private var composerFocused: Bool

    private var status: AgentTeamStatus {
        AgentTeamValidator.status(roles: agent.roles, models: models.models, installed: models.installedIDs)
    }

    private static let examples = [
        "Summarize what I should know before starting a small Swift project.",
        "Plan a three-day study schedule for an exam.",
        "Write a short product description and check it for clarity."
    ]

    var body: some View {
        Group {
            if case .ready(let leader, let builders) = status {
                workspace(leader: leader, builders: builders)
            } else {
                unavailable
            }
        }
        .onAppear { chats.selectOrCreate() }
        .sheet(isPresented: $showTeam) {
            if case .ready(let leader, let builders) = status {
                AgentTeamPanel(leader: leader, builders: builders)
            }
        }
        .alert("Rename conversation", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $renameText)
            Button("Save") {
                if let renaming { chats.rename(renaming.id, to: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete this Agent Chat?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete conversation", role: .destructive) {
                if let id = chats.selectedID { chats.delete(id) }
            }
        } message: {
            Text("This deletes only this Agent Chat. Regular chats are not affected.")
        }
    }

    // MARK: - Unavailable

    private var unavailable: some View {
        AdaptiveScrollView(maxContentWidth: 700) {
            VStack(spacing: 16) {
                Image(systemName: "person.3.sequence")
                    .font(.system(size: 34)).foregroundStyle(Palette.silver)
                Text("Agent Chat is not ready")
                    .font(.system(size: 20, weight: .semibold))
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(status.problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.circle")
                            .font(.system(size: 13)).foregroundStyle(Palette.secondaryText)
                    }
                }
                Button { router.select(.agent) } label: {
                    Text("Repair team in Agent Mode")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 18).padding(.vertical, 12)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.roundedRectangle(radius: 14))
                Text("Your Agent Chat conversations are kept.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Workspace

    private func workspace(leader: AgentMember, builders: [AgentMember]) -> some View {
        VStack(spacing: 0) {
            if let notice = chats.recoveryNotice ?? chats.saveError {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 18).padding(.top, 8)
            }
            header(leader: leader, builders: builders)
            Group {
                if let conversation = chats.selected, !conversation.messages.isEmpty || orchestrator.isRunning {
                    transcript(conversation)
                } else {
                    emptyState(leader: leader, builders: builders)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let notice = orchestrator.notice {
                Text(notice).font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 18).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .liquidGlass(cornerRadius: 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Pin the composer to the actual safe-area edge. SwiftUI moves this inset above the
        // keyboard and recalculates it for portrait, landscape, and Stage Manager window sizes.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composer(leader: leader)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: orchestrator.isRunning)
    }

    private func header(leader: AgentMember, builders: [AgentMember]) -> some View {
        SystemGlassContainer(spacing: 12) {
            HStack(spacing: 12) {
                Menu {
                    ForEach(chats.conversations) { conversation in
                        Button(conversation.title) { chats.selectedID = conversation.id }
                    }
                    Divider()
                    Button { chats.create() } label: { Label("New Agent Chat", systemImage: "square.and.pencil") }
                    if let current = chats.selected {
                        Button { renameText = current.title; renaming = current } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chats.selected?.title ?? AgentChatStore.defaultTitle)
                            .font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        Text("Leader: \(leader.name) · \(builders.count) Builder(s)")
                            .font(.system(size: 11)).foregroundStyle(Palette.secondaryText).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Button { showTeam = true } label: {
                    Image(systemName: "person.3")
                        .font(.system(size: 15))
                        .frame(width: 38, height: 38)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.circle)
                .accessibilityLabel("Team")
                Button { chats.create() } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 15))
                        .frame(width: 38, height: 38)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.circle)
                .accessibilityLabel("New Agent Chat")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func emptyState(leader: AgentMember, builders: [AgentMember]) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 22) {
                    Spacer(minLength: 18)
                    TeamAvatars(leader: leader, builders: builders)
                    VStack(spacing: 8) {
                        Text("Your AI team is ready.")
                            .font(.system(size: 24, weight: .semibold))
                            .multilineTextAlignment(.center)
                        Text("Give your Leader a task. Your Builders will help get it done.")
                            .font(.system(size: 14)).foregroundStyle(Palette.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    VStack(spacing: 10) {
                        ForEach(Self.examples, id: \.self) { example in
                            Button {
                                draft = example
                                composerFocused = true
                            } label: {
                                Text(example)
                                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.88))
                                    .multilineTextAlignment(.leading)
                                    .padding(.horizontal, 14).padding(.vertical, 12)
                                    .frame(maxWidth: 520, alignment: .leading)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                            .adaptiveGlassButtonStyle()
                            .buttonBorderShape(.roundedRectangle(radius: 14))
                        }
                    }
                    Spacer(minLength: 18)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, proxy.size.height < 520 ? 6 : 12)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func transcript(_ conversation: AgentConversation) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(conversation.messages) { message in
                        messageRow(message)
                            .id(message.id)
                    }
                    if orchestrator.isRunning {
                        liveActivity
                            .id("live")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: conversation.messages.count) { _, _ in
                if let last = conversation.messages.last {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .onChange(of: orchestrator.activity.count) { _, _ in
                withAnimation { proxy.scrollTo("live", anchor: .bottom) }
            }
        }
    }

    private func messageRow(_ message: AgentChatMessage) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if message.isUser { Spacer(minLength: 28) }
            VStack(alignment: .leading, spacing: 10) {
                if message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("The team finished this run, but there is no visible reply. Open the activity panel to review its steps.")
                        .font(.system(size: 14)).foregroundStyle(Palette.secondaryText)
                } else {
                    MarkdownText(source: message.text)
                }

                if !message.isUser, let artifact = AgentArtifactParser.htmlArtifact(in: message.text) {
                    AgentHTMLAttachmentCard(artifact: artifact)
                }
                if !message.isUser, !message.activity.isEmpty {
                    AgentActivityDisclosure(activity: message.activity)
                }
            }
            .padding(message.isUser ? 14 : 10)
            .frame(maxWidth: 760, alignment: .leading)
            .background {
                if message.isUser {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.09))
                } else {
                    Color.clear
                }
            }
            if !message.isUser { Spacer(minLength: 28) }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
    }

    /// Live steps from the orchestrator while a turn runs. Each entry is a real event.
    private var liveActivity: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Team is working").font(.system(size: 12, weight: .semibold))
            }
            ForEach(orchestrator.activity) { item in
                ActivityRow(item: item)
            }
        }
        .padding(14)
        .frame(maxWidth: 620, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func composer(leader: AgentMember) -> some View {
        VStack(spacing: 7) {
            SystemGlassContainer(spacing: 10) {
                HStack(alignment: .bottom, spacing: 9) {
                    TextField("Give \(leader.name) a task", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($composerFocused)
                        .submitLabel(.send)
                        .onSubmit { if !orchestrator.isRunning { send(leader: leader) } }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 10)
                        .liquidGlass(cornerRadius: 22)

                    if orchestrator.isRunning {
                        Button { orchestrator.stop() } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 13, weight: .bold)).foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                        }
                        .adaptiveGlassButtonStyle()
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Stop")
                    } else {
                        Button { send(leader: leader) } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                        }
                        .adaptiveGlassButtonStyle()
                        .buttonBorderShape(.circle)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.35 : 1)
                        .accessibilityLabel("Send")
                    }
                }
                .frame(maxWidth: 820)
            }
            Text("Runs locally · Builders work one at a time on this iPad")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.38))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: 820, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.top, 11)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }

    private func send(leader: AgentMember) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if chats.selectedID == nil { chats.create() }
        guard let id = chats.selectedID else { return }
        draft = ""
        orchestrator.send(text, to: id, team: status)
        Haptics.tap()
    }
}

/// A persistent, expandable activity panel attached to each assistant message.
struct AgentActivityDisclosure: View {
    let activity: [AgentActivity]
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { expanded.toggle() }
                Haptics.tap()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.silver)
                    Text("Agent activity")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Text("\(activity.count)")
                        .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.secondaryText)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.white.opacity(0.08), in: Capsule())
                    Spacer(minLength: 8)
                    Text(expanded ? "Hide steps" : "View steps")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.secondaryText)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.secondaryText)
                        .contentTransition(.symbolEffect(.replace))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Hides the agent activity steps" : "Shows the agent activity steps")

            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(activity) { item in
                        ActivityRow(item: item)
                    }
                }
                .padding(.top, 3)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
    }
}

/// Turns a complete HTML code block into a real file that can be saved or shared from iPadOS.
struct AgentHTMLAttachmentCard: View {
    let artifact: AgentHTMLArtifact
    @State private var fileURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(artifact.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(fileURL?.lastPathComponent ?? "Standalone HTML file")
                    .font(.system(size: 10)).foregroundStyle(Palette.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let fileURL {
                ShareLink(item: fileURL) {
                    Label("Save", systemImage: "square.and.arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.capsule)
                .accessibilityLabel("Save HTML file")
            } else if let errorMessage {
                Text(errorMessage).font(.system(size: 10)).foregroundStyle(Palette.secondaryText)
                    .lineLimit(2)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7))
        .onAppear(perform: prepareFile)
    }

    private func prepareFile() {
        guard fileURL == nil else { return }
        do {
            fileURL = try FileExporter.write(artifact.html, title: artifact.title, as: .html)
            errorMessage = nil
        } catch {
            errorMessage = "Could not create file"
        }
    }
}

/// Leader and Builder avatars, as a quiet visual of the team.
struct TeamAvatars: View {
    let leader: AgentMember
    let builders: [AgentMember]

    var body: some View {
        HStack(spacing: -10) {
            avatar(initials: initials(leader.name), size: 64, emphasized: true)
            ForEach(builders) { builder in
                avatar(initials: initials(builder.name), size: 48, emphasized: false)
            }
        }
    }

    private func avatar(initials: String, size: CGFloat, emphasized: Bool) -> some View {
        Text(initials)
            .font(.system(size: size * 0.32, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(emphasized ? 0.16 : 0.08)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
    }

    private func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

/// One activity entry: who did what, with which model, and how long it took. Shows real results only.
struct ActivityRow: View {
    let item: AgentActivity

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint)
                Text("\(item.role) · \(item.agentName)")
                    .font(.system(size: 12, weight: .semibold))
                Text(label)
                    .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                Spacer(minLength: 4)
                if let seconds = item.seconds {
                    Text(String(format: "%.1f s", seconds))
                        .font(.system(size: 10).monospacedDigit()).foregroundStyle(Palette.secondaryText)
                }
            }
            if let task = item.task, !task.isEmpty {
                Text(task).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let detail = item.detail, !detail.isEmpty {
                Text(detail).font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var label: String {
        switch item.kind {
        case .leaderAnalyzing: return "analyzing the request"
        case .leaderPlan: return "plan"
        case .taskAssigned: return "assigned"
        case .builderRunning: return item.status == .done ? "response received" : "working"
        case .leaderReview: return "reviewing results"
        case .revisionRequested: return "revision requested"
        case .finalAnswer: return "final answer"
        case .note: return "note"
        case .stopped: return "stopped"
        case .failed: return "failed"
        }
    }

    private var icon: String {
        switch item.status {
        case .running: return "circle.dotted"
        case .done: return "checkmark.circle"
        case .failed: return "xmark.octagon"
        }
    }

    private var tint: Color {
        item.status == .failed ? .white : Palette.silver
    }
}

/// Leader and Builder status: model availability and enabled state. Changes are made in Agent Mode.
struct AgentTeamPanel: View {
    let leader: AgentMember
    let builders: [AgentMember]
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AdaptiveScrollView(maxContentWidth: 980) {
                VStack(alignment: .leading, spacing: 16) {
                    section("Leader") {
                        memberRow(leader)
                    }
                    section("Builders") {
                        ForEach(builders) { builder in
                            memberRow(builder)
                        }
                    }
                    Button {
                        dismiss()
                        router.select(.agent)
                    } label: {
                        Label("Change team in Agent Mode", systemImage: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .adaptiveGlassButtonStyle()
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    Text("Changing the team does not delete Agent Chat history.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                }
            }
            .navigationTitle("Team")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.6)
                .foregroundStyle(.white.opacity(0.42))
            content()
        }
    }

    private func memberRow(_ member: AgentMember) -> some View {
        let model = models.model(id: member.id)
        let installed = model.map { models.isInstalled($0) } ?? false
        return GlassPanel {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(member.name).font(.system(size: 14, weight: .semibold))
                    Text(member.role == .leader ? "Plans and reviews" : "Carries out tasks")
                        .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                }
                Spacer(minLength: 8)
                Label(installed ? "Available" : "Unavailable",
                      systemImage: installed ? "checkmark.circle" : "exclamationmark.circle")
                    .font(.system(size: 11, weight: .medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
