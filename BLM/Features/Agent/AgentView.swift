import SwiftUI

/// Agent Mode setup. Agent Chat is unlocked only after the team passes validation here.
struct AgentView: View {
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var agent: AgentSettings
    @EnvironmentObject private var router: AppRouter
    @State private var showTeamEditor = false
    @State private var result: SetupResult?
    @State private var confirmReset = false

    struct SetupResult: Identifiable {
        let id = UUID()
        let title: String
        let body: String
        let succeeded: Bool
    }

    private var status: AgentTeamStatus {
        AgentTeamValidator.status(roles: agent.roles, models: models.models, installed: models.installedIDs)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(eyebrow: "Agent", title: "Agent mode",
                           subtitle: "One Leader plans and reviews. Builders carry out tasks, each on its own model. Agent Chat appears in the sidebar once the team is complete.")
                teamPanel
                if agent.isEnabled {
                    readyPanel
                }
            }
            .padding(28)
        }
        .sheet(isPresented: $showTeamEditor) {
            AgentTeamEditor()
        }
        .alert(result?.title ?? "", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(result?.body ?? "")
        }
        .confirmationDialog("Reset the team?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset team", role: .destructive) {
                agent.reset()
                Haptics.tap()
            }
        } message: {
            Text("This clears the Leader and Builders and hides Agent Chat. Your Agent Chat conversations are kept.")
        }
    }

    private var teamPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                switch status {
                case .ready(let leader, let builders):
                    row("Leader", leader.name)
                    row("Builders", builders.map(\.name).joined(separator: ", "))
                    Text("The team is complete.")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                case .incomplete(let problems):
                    Text("Setup is not complete").font(.system(size: 14, weight: .semibold))
                    ForEach(problems, id: \.self) { problem in
                        Label(problem, systemImage: "exclamationmark.circle")
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button { showTeamEditor = true } label: {
                    Label("Edit team", systemImage: "person.3")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .liquidGlass(cornerRadius: 14)
                }
                .buttonStyle(PressableButtonStyle())

                Button { completeSetup() } label: {
                    Label("Complete setup", systemImage: "checkmark.seal")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Palette.frost, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressableButtonStyle())

                if agent.isEnabled || !agent.roles.isEmpty {
                    Button(role: .destructive) { confirmReset = true } label: {
                        Text("Reset team").font(.system(size: 13))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var readyPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                if AgentTeamValidator.chatAvailable(enabled: agent.isEnabled, status: status) {
                    Label("Agent Chat is available in the sidebar.", systemImage: "sidebar.left")
                        .font(.system(size: 13, weight: .semibold))
                    Button { router.select(.agentChat) } label: {
                        Text("Open Agent Chat")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .liquidGlass(cornerRadius: 14)
                    }
                    .buttonStyle(PressableButtonStyle())
                } else {
                    Label("Agent Chat is hidden until the team is repaired.", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Open Edit team to fix the problems listed above, then complete setup again.")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                }
                Button { agent.isEnabled = false } label: {
                    Text("Turn off Agent Chat").font(.system(size: 13))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    /// Validates the team. On success it switches Agent Chat on. On failure it leaves Agent Chat off and explains why.
    private func completeSetup() {
        switch status {
        case .ready:
            agent.isEnabled = true
            Haptics.success()
            result = SetupResult(title: "Agent Chat is ready",
                                 body: "Your team is saved. Agent Chat now appears in the sidebar, and the team is checked again at every launch.",
                                 succeeded: true)
        case .incomplete(let problems):
            agent.isEnabled = false
            Haptics.error()
            result = SetupResult(title: "Setup is not complete",
                                 body: problems.joined(separator: "\n"), succeeded: false)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 16)
            Text(value).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.trailing)
        }
    }
}

/// Assigns each installed model a role. Changes are saved as they are made.
struct AgentTeamEditor: View {
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var agent: AgentSettings
    @Environment(\.dismiss) private var dismiss

    private var installed: [ModelDefinition] {
        models.models.filter { models.isInstalled($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if installed.isEmpty {
                        Text("No models are installed. Download models in the Models screen first.")
                            .font(.system(size: 13)).foregroundStyle(Palette.secondaryText)
                    }
                    ForEach(installed) { model in
                        GlassPanel {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(model.name).font(.system(size: 14, weight: .semibold))
                                Picker("Role", selection: Binding(
                                    get: { agent.role(for: model.id) },
                                    set: { agent.setRole($0, for: model.id) }
                                )) {
                                    ForEach(AgentRole.allCases) { role in
                                        Text(role.title).tag(role)
                                    }
                                }
                                .pickerStyle(.segmented)
                                Text(agent.role(for: model.id).summary)
                                    .font(.system(size: 11)).foregroundStyle(Palette.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(24)
            }
            .navigationTitle("Team")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(.ultraThinMaterial)
    }
}
