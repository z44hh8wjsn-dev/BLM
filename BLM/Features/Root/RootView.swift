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

/// Sidebar built from explicit buttons. The earlier List(selection:) version did not respond to taps
/// on this device, so navigation is driven directly by the router.
struct SidebarView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var models: ModelManager

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image("AppMark")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("BLM")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("LOCAL INTELLIGENCE")
                        .font(.system(size: 8, weight: .bold)).tracking(1.5)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 16)

            ForEach(AppSection.allCases) { section in
                SidebarRow(section: section, isSelected: router.section == section) {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        router.section = section
                    }
                }
            }

            Spacer(minLength: 12)

            HStack(spacing: 7) {
                Circle().fill(.green).frame(width: 7, height: 7)
                Text(models.selectedModel?.name ?? "No model selected")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct SidebarRow: View {
    let section: AppSection
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: section.icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.cyan.opacity(0.85))
                    .frame(width: 26)
                Text(section.title)
                    .font(.system(size: 16, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(isSelected ? 1 : 0.85))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.12) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
