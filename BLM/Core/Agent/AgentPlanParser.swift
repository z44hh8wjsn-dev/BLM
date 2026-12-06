import Foundation


/// Shared guard. Regular chat and Agent Chat never load models at the same time, because they share one engine.
@MainActor
enum InferenceLease {
    private(set) static var agentRunning = false

    static func setAgentRunning(_ running: Bool) {
        agentRunning = running
    }
}

enum AgentRunError: LocalizedError {
    case modelMissing(String)

    var errorDescription: String? {
        switch self {
        case .modelMissing(let name):
            return "\(name) is no longer in the library, so the team cannot run. Repair the team in Agent Mode."
        }
    }
}

/// Reads the Leader's and Builders' replies. Accepts JSON with a "mode" field, and falls back to plain text.
enum AgentPlanParser {
    struct BuilderTask: Equatable {
        let builder: String
        let task: String
    }

    enum Plan: Equatable {
        case direct(String)
        case delegate([BuilderTask])
        case final(String)
        case revise([BuilderTask])
        case unstructured(String)
    }

    /// Visible text only. Hidden thinking blocks are removed.
    static func visibleText(_ raw: String) -> String {
        ThinkingFilter.process(raw).visible.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parsePlan(_ raw: String) -> Plan {
        let text = visibleText(raw)
        guard let object = jsonObject(in: text), let mode = object["mode"] as? String else {
            return .unstructured(text)
        }
        switch mode.lowercased() {
        case "direct":
            return .direct(object["answer"] as? String ?? text)
        case "delegate":
            let tasks = parseTasks(object["tasks"])
            return tasks.isEmpty ? .unstructured(text) : .delegate(tasks)
        default:
            return .unstructured(text)
        }
    }

    static func parseReview(_ raw: String) -> Plan {
        let text = visibleText(raw)
        guard let object = jsonObject(in: text), let mode = object["mode"] as? String else {
            return .unstructured(text)
        }
        switch mode.lowercased() {
        case "final":
            return .final(object["answer"] as? String ?? text)
        case "revise":
            let tasks = parseTasks(object["tasks"])
            return tasks.isEmpty ? .final(text) : .revise(tasks)
        default:
            return .unstructured(text)
        }
    }

    static func clip(_ text: String, _ limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit)) + "…"
    }

    private static func jsonObject(in text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func parseTasks(_ value: Any?) -> [BuilderTask] {
        guard let items = value as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let builder = item["builder"] as? String, let task = item["task"] as? String,
                  !builder.isEmpty, !task.isEmpty else { return nil }
            return BuilderTask(builder: builder, task: task)
        }
    }
}

/// Instructions for each role. They ask for structured replies and nothing else.
enum AgentPrompts {
    static func leaderPlan(_ builders: [AgentMember]) -> String {
        let names = builders.map { "\"\($0.name)\"" }.joined(separator: ", ")
        return """
        You are the Leader of a local AI team. Your Builders are: \(names). \
        Decide whether the request needs Builders. Reply with JSON only. \
        For a simple question, reply: {"mode":"direct","answer":"<your complete answer>"}. \
        For coding, websites, browser games, or file-generation requests, delegate to a Builder and ask for a complete, runnable file. \
        For other work that needs Builders, reply: {"mode":"delegate","tasks":[{"builder":"<Builder name>","task":"<a clear, self-contained task>"}]}. \
        Use only the Builder names listed above.
        """
    }

    static func review(canRevise: Bool) -> String {
        let revision = canRevise
            ? "If a Builder must redo work, reply: {\"mode\":\"revise\",\"tasks\":[{\"builder\":\"<name>\",\"task\":\"<what to fix>\"}]}."
            : "You may not request more work now, so reply with mode final."
        return """
        You are the Leader. You receive the Builders' results. Check them against the request. Reply with JSON only. \
        If the results are good, reply: {"mode":"final","answer":"<one complete answer for the user>"}. \
        For code or file requests, preserve the complete Builder source in the answer; never replace it with a summary. \(revision)
        """
    }

    static func reviewInput(request: String, results: [(name: String, task: String, output: String)]) -> String {
        let body = results.map { "[\($0.name)] Task: \($0.task)\nResult: \($0.output)" }.joined(separator: "\n\n")
        return "Request:\n\(request)\n\nBuilder results:\n\(body)"
    }

    static func builder(name: String) -> String {
        """
        You are \(name), a Builder on a local AI team. Complete only the task you are given. Be accurate.
        For code, websites, games, or requested files, return the complete runnable source, not pseudocode or a summary.
        For HTML, return one complete standalone HTML document with CSS and JavaScript included, inside a single ```html fenced code block.
        Do not omit parts with phrases like 'continue here' or 'same as above'.
        """
    }

    static func builderInput(request: String, task: String) -> String {
        "Original request:\n\(request)\n\nYour task:\n\(task)"
    }
}
