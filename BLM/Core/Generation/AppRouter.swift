import Foundation

enum AppSection: String, CaseIterable, Identifiable {
    case home, chat, agent, agentChat, booster, models, library, tools, voice, camera, settings, reportBugs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .chat: return "AI Chat"
        case .models: return "Models"
        case .library: return "Library"
        case .tools: return "AI Tools"
        case .voice: return "Voice"
        case .camera: return "Camera"
        case .settings: return "Settings"
        case .agent: return "Agent"
        case .booster: return "AI Booster"
        case .agentChat: return "Agent Chat"
        case .reportBugs: return "Report Bugs"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .chat: return "bubble.left.and.text.bubble.right"
        case .models: return "square.stack.3d.up"
        case .library: return "books.vertical"
        case .tools: return "wand.and.stars"
        case .voice: return "waveform"
        case .camera: return "viewfinder"
        case .settings: return "slider.horizontal.3"
        case .agent: return "person.2"
        case .booster: return "speedometer"
        case .agentChat: return "person.3.fill"
        case .reportBugs: return "ladybug"
        }
    }
}

struct AutoBugReportDraft: Equatable, Sendable {
    let title: String
    let details: String
    let screenName: String
}

/// Holds navigation and sidebar state so any screen can open a conversation or switch sections.
@MainActor
final class AppRouter: ObservableObject {
    @Published var section: AppSection = .home
    @Published var conversationID: UUID?
    @Published var isSidebarOpen = false
    @Published var autoBugReportDraft: AutoBugReportDraft?
    @Published var pendingShortcutMessage: String?

    func select(_ section: AppSection) {
        self.section = section
        isSidebarOpen = false
    }

    func openConversation(_ id: UUID) {
        conversationID = id
        section = .chat
        isSidebarOpen = false
    }

    func startNewConversation() {
        conversationID = nil
        section = .chat
        isSidebarOpen = false
    }

    func toggleSidebar() { isSidebarOpen.toggle() }
    func openSidebar() { isSidebarOpen = true }
    func closeSidebar() { isSidebarOpen = false }

    func openAutoBugReport(_ draft: AutoBugReportDraft) {
        autoBugReportDraft = draft
        section = .reportBugs
        isSidebarOpen = false
    }

    func consumeShortcutRequest() {
        let key = "blm.shortcut.pendingMessage"
        guard let value = UserDefaults.standard.string(forKey: key) else { return }
        let message = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        UserDefaults.standard.removeObject(forKey: key)
        pendingShortcutMessage = message
        startNewConversation()
    }
}
