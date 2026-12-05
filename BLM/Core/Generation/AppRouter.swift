import Foundation

enum AppSection: String, CaseIterable, Identifiable {
    case home, chat, agent, models, library, tools, voice, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .chat: return "AI Chat"
        case .models: return "Models"
        case .library: return "Library"
        case .tools: return "AI Tools"
        case .voice: return "Voice"
        case .settings: return "Settings"
        case .agent: return "Agent"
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
        case .settings: return "slider.horizontal.3"
        case .agent: return "person.2"
        }
    }
}

/// Holds navigation and sidebar state so any screen can open a conversation or switch sections.
@MainActor
final class AppRouter: ObservableObject {
    @Published var section: AppSection = .home
    @Published var conversationID: UUID?
    @Published var isSidebarOpen = false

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
}
