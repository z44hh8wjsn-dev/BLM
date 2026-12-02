import Foundation

enum AppSection: String, CaseIterable, Identifiable {
    case home, chat, models, library, tools, voice, settings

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
        }
    }
}

/// Holds navigation state so any screen can open a conversation or switch sections.
@MainActor
final class AppRouter: ObservableObject {
    @Published var section: AppSection = .home
    @Published var conversationID: UUID?

    func openConversation(_ id: UUID) {
        conversationID = id
        section = .chat
    }

    func startNewConversation() {
        conversationID = nil
        section = .chat
    }
}
