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
        VStack(spacing: 18) {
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
                    .liquidGlass(cornerRadius: 14)
            }
            .buttonStyle(PressableButtonStyle())
            Text("Your Agent Chat conversations are kept.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Workspace

    private func workspace(leader: AgentMember, builders: [AgentMember]) -> some View {
        VStack(spacing: 0) {
            if let notice = chats.recoveryNotice ?? chats.saveError {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 20).padding(.top, 8)
            }
            header(leader: leader, builders: builders)
            if let conversation = chats.selected, !conversation.messages.isEmpty || orchestrator.isRunning {
                transcript(conversation)
            } else {
                emptyState(leader: leader, builders: builders)
            }
            if let notice = orchestrator.notice {
                Text(notice).font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                    .padding(.horizontal, 24).padding(.bottom, 4)
            }
            composer(leader: leader)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: orchestrator.isRunning)
    }

    private func header(leader: AgentMember, builders: [AgentMember]) -> some View {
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
                    .liquidGlass(cornerRadius: 12)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Team")
            Button { chats.create() } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 15))
                    .frame(width: 38, height: 38)
                    .liquidGlass(cornerRadius: 12)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("New Agent Chat")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func emptyState(leader: AgentMember, builders: [AgentMember]) -> some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            TeamAvatars(leader: leader, builders: builders)
            VStack(spacing: 8) {
                Text("Your AI team is ready.")
                    .font(.system(size: 24, weight: .semibold))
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
                            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .frame(maxWidth: 520, alignment: .leading)
                            .liquidGlass(cornerRadius: 16)
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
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
        HStack {
            if message.isUser { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 8) {
                Text(message.text)
                    .font(.system(size: 15))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if !message.isUser, !message.activity.isEmpty {
                    DisclosureGroup("Agent activity (\(message.activity.count))") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(message.activity) { item in
                                ActivityRow(item: item)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .font(.system(size: 12))
                    .tint(Palette.silver)
                }
            }
            .padding(14)
            .frame(maxWidth: 620, alignment: .leading)
            .background {
                if message.isUser {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.1))
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.clear)
                }
            }
            if !message.isUser { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity)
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
        .liquidGlass(cornerRadius: 18)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func composer(leader: AgentMember) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Give \(leader.name) a task", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($composerFocused)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .liquidGlass(cornerRadius: 22)
                if orchestrator.isRunning {
                    Button { orchestrator.stop() } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 44, height: 44)
                            .background(Palette.frost, in: Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityLabel("Stop")
                } else {
                    Button { send(leader: leader) } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 44, height: 44)
                            .background(Palette.frost, in: Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.3 : 1)
                    .accessibilityLabel("Send")
                }
            }
            Text("Text only in Agent Chat for now. Builders run one after another on this iPad.")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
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
            ScrollView {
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
                            .liquidGlass(cornerRadius: 14)
                    }
                    .buttonStyle(PressableButtonStyle())
                    Text("Changing the team does not delete Agent Chat history.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                }
                .padding(24)
            }
            .navigationTitle("Team")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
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
