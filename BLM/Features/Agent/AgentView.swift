import SwiftUI

struct AgentView: View {
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var agent: AgentSettings
    @State private var showSetup = false

    private var installed: [ModelDefinition] {
        models.models.filter { models.isInstalled($0) }
    }

    private var requirement: String? {
        AgentSettings.requirement(
            installedCount: installed.count,
            hasLeader: installed.contains { agent.role(for: $0.id) == .leader })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(eyebrow: "Agent", title: "Agent mode",
                           subtitle: "Several downloaded models work together. One leads, others build. Use @mentions in chat to direct them.")

                GlassPanel {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle(isOn: $agent.isEnabled) {
                            Text("Agent mode").font(.system(size: 15, weight: .semibold))
                        }
                        .disabled(!agent.isEnabled && requirement != nil)
                        if let requirement {
                            Text(requirement).font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                        }
                        Button { showSetup = true } label: {
                            Label("Set up agent", systemImage: "slider.horizontal.3")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .liquidGlass(cornerRadius: 14)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !installed.isEmpty {
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(installed) { model in
                                HStack {
                                    Text(model.name).font(.system(size: 13, weight: .medium))
                                    Spacer()
                                    Text(agent.role(for: model.id).title)
                                        .font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(28)
        }
        .sheet(isPresented: $showSetup) {
            AgentSetupSheet()
        }
    }
}

/// Liquid Glass setup popup. Shows the role picker when enough models are installed, or the requirement otherwise.
struct AgentSetupSheet: View {
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var agent: AgentSettings
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dismiss) private var dismiss

    private var installed: [ModelDefinition] {
        models.models.filter { models.isInstalled($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if installed.count < AgentSettings.minimumModels {
                        requirementPanel
                    } else {
                        rolePanel
                    }
                }
                .padding(24)
            }
            .navigationTitle("Agent mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
    }

    private var requirementPanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 14) {
                Label("Agent mode", systemImage: "person.2")
                    .font(.system(size: 16, weight: .semibold))
                Text("You need to download at least \(AgentSettings.minimumModels) models before agent mode can run.")
                    .font(.system(size: 14)).foregroundStyle(Palette.secondaryText)
                Button {
                    router.select(.models)
                    dismiss()
                } label: {
                    Text("Open Models")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .liquidGlass(cornerRadius: 14)
                }
                .buttonStyle(PressableButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rolePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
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
            if let message = AgentSettings.requirement(
                installedCount: installed.count,
                hasLeader: installed.contains { agent.role(for: $0.id) == .leader }) {
                Text(message).font(.system(size: 12)).foregroundStyle(Palette.secondaryText)
            }
        }
    }
}
