import SwiftUI

/// Adaptive shell. The sidebar is a drawer that slides over the content and dims it,
/// opened from the top-left button or by swiping in from the left edge.
struct RootView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var agent: AgentSettings
    @EnvironmentObject private var models: ModelManager
    @State private var dragOffset: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var screenErrorDetector = ScreenAutoErrorDetector()
    @StateObject private var crashMonitor = CrashSessionMonitor()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let compactHeight = proxy.size.height < 650
            let landscape = proxy.size.width > proxy.size.height
            let drawerRatio: CGFloat = landscape ? 0.36 : 0.62
            let drawerWidth = min(proxy.size.width, min(360, max(220, proxy.size.width * drawerRatio)))
            let drawerShape = UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: 0, bottomLeading: 0, bottomTrailing: 28, topTrailing: 28),
                style: .continuous
            )
            ZStack(alignment: .leading) {
                AmbientBackground(accent: settings.accent.color)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar(compactHeight: compactHeight)
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if router.isSidebarOpen {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .transition(.opacity)
                        .onTapGesture { router.closeSidebar() }
                }

                if !router.isSidebarOpen {
                    HStack(spacing: 0) {
                        Color.clear
                            .frame(width: 24)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 12)
                                    .onEnded { value in
                                        if value.translation.width > 60 { router.openSidebar() }
                                    })
                        Spacer(minLength: 0)
                    }
                }

                SidebarView(width: drawerWidth, compactHeight: compactHeight)
                    .frame(width: drawerWidth)
                    .frame(maxHeight: .infinity)
                    .background {
                        Color.clear.liquidGlass(in: drawerShape)
                    }
                    .clipShape(drawerShape)
                    .shadow(color: .black.opacity(0.42), radius: 24, x: 8, y: 0)
                    .opacity(router.isSidebarOpen ? 1 : 0.94)
                    .scaleEffect(router.isSidebarOpen ? 1 : 0.985, anchor: .leading)
                    .blur(radius: router.isSidebarOpen ? 0 : 2)
                    .offset(x: router.isSidebarOpen ? min(0, dragOffset) : -drawerWidth - 30)
                    .allowsHitTesting(router.isSidebarOpen)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24, coordinateSpace: .local)
                            .onChanged { value in
                                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                                dragOffset = min(0, value.translation.width)
                            }
                            .onEnded { value in
                                if value.translation.width < -70 { router.closeSidebar() }
                                dragOffset = 0
                            })
                    .zIndex(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Do not clip this root ZStack: AmbientBackground ignores the safe area
            // and must remain visible behind the status bar and home indicator.
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: router.isSidebarOpen)
        }
        .transaction { transaction in
            if settings.reduceAnimations || reduceMotion { transaction.animation = nil }
        }
        .onAppear {
            router.consumeShortcutRequest()
            auditCurrentScreen(router.section)
        }
        .onChange(of: router.section) { _, section in
            auditCurrentScreen(section)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            router.consumeShortcutRequest()
            auditCurrentScreen(router.section)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled else { break }
                guard scenePhase == .active else { continue }
                auditCurrentScreen(router.section)
            }
        }
        .alert("BLM detected a possible crash or abnormal exit", isPresented: $crashMonitor.showRecoveryNotice) {
            Button("Review report") { router.openAutoBugReport(crashMonitor.recoveryDraft) }
            Button("Copy diagnostics") { crashMonitor.copyDiagnostics() }
            Button("Dismiss", role: .cancel) { }
        } message: {
            Text("BLM checks for an unclean previous session and also receives crash diagnostics from iPadOS through MetricKit when they become available. Reports may be delayed; force-quits and memory-pressure terminations can look similar.")
        }
    }

    private func auditCurrentScreen(_ section: AppSection) {
        guard section != .reportBugs else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(850))
            guard router.section == section else { return }
            guard let draft = await screenErrorDetector.inspectCurrentScreen(screenName: section.title) else { return }
            router.openAutoBugReport(draft)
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
            case .agent: AgentView()
            case .agentChat: AgentChatView()
            case .booster: AIBoosterView()
            case .settings: SettingsView()
            case .reportBugs: AutoBugReportView()
            }
        }
        .transition(BLMTransitions.screen)
        .animation(reduceMotion || settings.reduceAnimations ? nil : .spring(response: 0.42, dampingFraction: 0.9), value: router.section)
    }

    private func topBar(compactHeight: Bool) -> some View {
        HStack(spacing: 12) {
            Button { router.toggleSidebar() } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: compactHeight ? 36 : 42, height: compactHeight ? 36 : 42)
            }
            .adaptiveGlassButtonStyle()
            .buttonBorderShape(.circle)
            .accessibilityLabel("Toggle sidebar")

            Text(router.section.title)
                .font(.system(size: 15, weight: .semibold))
                .contentTransition(.opacity)
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
        }
        .padding(.horizontal, compactHeight ? 12 : 18)
        .padding(.top, compactHeight ? 2 : 6)
        .padding(.bottom, compactHeight ? 2 : 4)
    }
}

struct SidebarView: View {
    let width: CGFloat
    var compactHeight: Bool = false
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var agent: AgentSettings

    @State private var searching = false
    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var showSkeleton = false
    @FocusState private var searchFocused: Bool

    private var open: Bool { router.isSidebarOpen }

    /// Visible only while Agent Chat is switched on and the saved team passes validation.
    private var agentChatAvailable: Bool {
        AgentTeamValidator.chatAvailable(
            enabled: agent.isEnabled,
            status: AgentTeamValidator.status(roles: agent.roles, models: models.models, installed: models.installedIDs))
    }
    /// Sidebar entries in A to Z order, excluding the chat entry which lives in the header.
    private let sections = AppSection.allCases
        .filter { $0 != .chat && $0 != .agentChat }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

    var body: some View {
        SystemGlassContainer(spacing: compactHeight ? 8 : 16) {
            VStack(alignment: .leading, spacing: compactHeight ? 4 : 6) {
                header
                newChatRow
                    .onChange(of: agentChatAvailable) { _, available in
                        // If the team stops being valid while Agent Chat is open, leave it for the setup screen.
                        if !available && router.section == .agentChat { router.select(.agent) }
                    }

                // Keep the navigation and recent conversations scrollable independently from
                // the brand header and model/settings footer. Landscape windows are much shorter.
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: compactHeight ? 3 : 6) {
                        ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                            SidebarRow(section: section, isSelected: router.section == section, namespace: selectionNamespace, compactHeight: compactHeight) {
                                Haptics.tap()
                                withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82)) {
                                    router.select(section)
                                }
                            }
                            .staggered(index: index + 1, visible: open)
                        }

                        if agentChatAvailable {
                            Text("AGENT TEAM")
                                .font(.system(size: 10, weight: .bold)).tracking(1.6)
                                .foregroundStyle(.white.opacity(0.42))
                                .padding(.horizontal, 14).padding(.top, 8)
                                .transition(.opacity)
                            SidebarRow(section: .agentChat, isSelected: router.section == .agentChat, namespace: selectionNamespace, compactHeight: compactHeight) {
                                Haptics.tap()
                                withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82)) {
                                    router.select(.agentChat)
                                }
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: agentChatAvailable)
                        }

                        recentSection
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                footer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.top, compactHeight ? 6 : 14)
        .padding(.bottom, compactHeight ? 6 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: router.isSidebarOpen) { _, isOpen in
            guard isOpen else { return }
            showSkeleton = true
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                showSkeleton = false
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if searching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                    TextField("Search chats", text: $query)
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 15))
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .liquidGlass(in: Capsule(), interactive: true)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                AnimatedBrandMark(size: 27)
                Text("BLM")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                    searching.toggle()
                    if !searching { query = "" }
                }
                if searching {
                    DispatchQueue.main.async { searchFocused = true }
                }
            } label: {
                Image(systemName: searching ? "xmark" : "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 36, height: 36)
            }
            .adaptiveGlassButtonStyle()
            .buttonBorderShape(.circle)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 10)
        .staggered(index: 0, visible: open)
    }

    private var newChatRow: some View {
        Button { router.startNewConversation() } label: {
            HStack(spacing: 14) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 26)
                Text("New chat")
                    .font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, compactHeight ? 8 : 12)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .adaptiveGlassButtonStyle()
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .staggered(index: 0, visible: open)
    }

    private var recentSection: some View {
        let items = Array(store.search(query).prefix(12))
        return VStack(alignment: .leading, spacing: 4) {
            Text("RECENT")
                .font(.system(size: 10, weight: .bold)).tracking(1.6)
                .foregroundStyle(.white.opacity(0.4))
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 4)
                .staggered(index: 8, visible: open)

            if showSkeleton {
                ForEach(0..<3, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.white.opacity(0.08))
                        .frame(width: [190.0, 130.0, 160.0][index], height: 11)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .shimmer()
                }
            } else if items.isEmpty {
                Text(query.isEmpty ? "No chats yet" : "No matches")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.horizontal, 14).padding(.vertical, 8)
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, conversation in
                    Button { router.openConversation(conversation.id) } label: {
                        Text(conversation.title)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .staggered(index: 9 + index, visible: open)
                }
            }
        }
    }

    private var footer: some View {
        let installed = models.selectedModel.map { models.isInstalled($0) } ?? false
        return HStack(spacing: 10) {
            Circle()
                .fill(installed ? Color.white : Color.white.opacity(0.3))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(models.selectedModel?.name ?? "No model selected")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text("Runs on this iPad")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
            Button { router.select(.settings) } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 36, height: 36)
            }
            .adaptiveGlassButtonStyle()
            .buttonBorderShape(.circle)
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.025))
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
        .staggered(index: 12, visible: open)
    }
}

struct SidebarRow: View {
    let section: AppSection
    let isSelected: Bool
    let namespace: Namespace.ID
    var compactHeight: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: section.icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.7))
                    .frame(width: 26)
                Text(section.title)
                    .font(.system(size: 16, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(isSelected ? 1 : 0.85))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, compactHeight ? 7 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    Color.clear
                        .liquidGlass(cornerRadius: 14, interactive: true)
                        .liquidGlassMorph("sidebar.selection", in: namespace)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

