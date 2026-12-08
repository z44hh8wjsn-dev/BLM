import Foundation

/// Conservative matching for explicit failure messages read by the local screen auditor.
enum ScreenErrorHeuristics {
    struct Match: Equatable, Sendable {
        let title: String
        let evidence: [String]
    }
    private static let rules: [(title: String, phrases: [String])] = [
        ("A loading or runtime error may be visible",
         ["something went wrong", "failed to load", "unable to load", "could not load",
          "couldn't load", "fatal error", "out of memory", "not enough memory"]),
        ("A connection error may be visible",
         ["network error", "connection failed", "unable to connect", "no internet connection", "request timed out"]),
        ("A permission error may be visible",
         ["permission denied", "not authorized", "access was denied"])
    ]
    static func match(in recognizedLines: [String]) -> Match? {
        let lines = recognizedLines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for rule in rules {
            let evidence = lines.filter { line in rule.phrases.contains { line.lowercased().contains($0) } }
            if !evidence.isEmpty { return Match(title: rule.title, evidence: Array(evidence.prefix(6))) }
        }
        return nil
    }
}
