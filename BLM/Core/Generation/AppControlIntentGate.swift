import Foundation

/// Deterministic permission gate for in-app model actions. It reads only the user's
/// actual chat text, never extracted attachment contents, OCR, model output, or web pages.
enum AppControlIntentGate {
    private static let politePrefixes = [
        "could you ", "can you ", "would you ", "please ", "go ahead and "
    ]

    private static let questionPrefixes = [
        "how ", "what ", "why ", "where ", "when ",
        "should i ", "can i ", "could i ", "do i ",
        "tell me how ", "explain "
    ]

    static func allowsAction(for rawMessage: String) -> Bool {
        var message = rawMessage
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !message.isEmpty else { return false }

        if questionPrefixes.contains(where: { message.hasPrefix($0) }) {
            return false
        }

        var changed = true
        while changed {
            changed = false
            for prefix in politePrefixes where message.hasPrefix(prefix) {
                message.removeFirst(prefix.count)
                message = message.trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
                break
            }
        }

        let navigationVerbs = [
            "open ", "go to ", "navigate to ", "take me to ", "show "
        ]
        let destinations = [
            "home", "settings", "models", "model manager", "library",
            "ai tools", "tools", "voice", "agent", "ai booster", "booster"
        ]
        if navigationVerbs.contains(where: { message.hasPrefix($0) }),
           destinations.contains(where: { message.contains($0) }) {
            return true
        }

        let chatCommands = [
            "start a new chat", "start new chat", "create a new chat",
            "create new chat", "open a new chat", "start a new conversation",
            "create a new conversation"
        ]
        if chatCommands.contains(where: { message.hasPrefix($0) }) {
            return true
        }

        let settingVerbs = [
            "turn on ", "turn off ", "turn ", "enable ", "disable ", "set ",
            "change ", "switch ", "increase ", "decrease ", "keep "
        ]
        let settingTargets = [
            "appearance", "dark mode", "light mode", "reduce animations",
            "local-only", "local only", "auto offload", "offload models",
            "screen awake", "keep screen awake", "reply length", "max tokens",
            "context budget"
        ]
        if settingVerbs.contains(where: { message.hasPrefix($0) }),
           settingTargets.contains(where: { message.contains($0) }) {
            return true
        }

        let modelVerbs = [
            "select ", "choose ", "switch to ", "use ", "change to "
        ]
        if modelVerbs.contains(where: { message.hasPrefix($0) }),
           message.contains("model") {
            return true
        }

        return false
    }
}
