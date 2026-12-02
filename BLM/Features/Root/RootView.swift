import SwiftUI

/// Adaptive shell: a sidebar on iPad landscape and portrait, collapsing to a stack when space is tight.
struct RootView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        ZStack {
            AmbientBackground(accent: settings.accent.color)
            NavigationSplitView {
                SidebarView()
                    .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 290)
            } detail: {
                detail
            }
            .navigationSplitViewStyle(.balanced)
        }
        .transaction { transaction in
            if settings.reduceAnimations { transaction.animation = nil }
        }
    }

    @ViewBuilder
    private var detail: some View {
        Group {
            switch router.section {
            case .home: HomeView()
            case .chat: ChatView()
            case .models: ModelsView()
            case .library: LibraryView()
            case .tools: AIToolsView()
            case .voice: VoiceView()
            case .settings: SettingsView()
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.99)))
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: router.section)
    }
}

struct SidebarView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var models: ModelManager

    var body: some View {
        // NOTE: List(selection:content:) with a non-optional binding is macOS-only.
        // The optional-selection overload below is the one available on iOS/iPadOS.
        List(selection: Binding<AppSection?>(get: { router.section }, set: { if let v = $0 { router.section = v } })) {
            Section {
                ForEach(AppSection.allCases) { section in
                    Label(section.title, systemImage: section.icon)
                        .font(.system(size: 15, weight: .medium))
                        .padding(.vertical, 4)
                        .tag(section as AppSection?)
                }
            } header: {
                HStack(spacing: 10) {
                    Image("AppMark")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 34, height: 34)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("BLM").font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("LOCAL INTELLIGENCE").font(.system(size: 8, weight: .bold)).tracking(1.5)
                    }
                }
                .textCase(nil)
                .padding(.bottom, 8)
            }
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(Color.white.opacity(0.06))
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 7) {
                Circle().fill(.green).frame(width: 7, height: 7)
                Text(models.selectedModel.map { "\($0.name)" } ?? "No model selected")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
            .padding(12)
        }
    }
}
