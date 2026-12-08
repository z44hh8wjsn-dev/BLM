import AppIntents
import Foundation

struct AskBLMIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask BLM"
    static var description = IntentDescription("Open BLM and put a message into the chat composer.")
    static var openAppWhenRun: Bool = true
    @Parameter(title: "Message", description: "The question or instruction for your selected local model.")
    var message: String

    static var parameterSummary: some ParameterSummary {
        Summary("Ask BLM about \(\.$message)")
    }

    func perform() async throws -> some IntentResult {
        let cleaned = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw AskBLMIntentError.emptyMessage }
        UserDefaults.standard.set(cleaned, forKey: "blm.shortcut.pendingMessage")
        return .result()
    }
}

private enum AskBLMIntentError: LocalizedError {
    case emptyMessage
    var errorDescription: String? { "Enter a message for BLM." }
}

struct BLMShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskBLMIntent(),
            phrases: [
                "Ask a question with \(.applicationName)",
                "Send a message to \(.applicationName)"
            ],
            shortTitle: "Ask BLM",
            systemImageName: "sparkles"
        )
    }
}
