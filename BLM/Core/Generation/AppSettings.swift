import Foundation
import SwiftUI

/// User preferences. Each value is written to UserDefaults as it changes.
@MainActor
final class AppSettings: ObservableObject {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, dark, light
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .dark: return .dark
            case .light: return .light
            }
        }
    }

    enum Accent: String, CaseIterable, Identifiable {
        // Monochrome only. Older saved values (cyan, blue, violet) fall back to silver.
        case silver, frost, graphite
        var id: String { rawValue }
        var color: Color {
            switch self {
            case .silver: return Palette.silver
            case .frost: return Palette.frost
            case .graphite: return Color(white: 0.55)
            }
        }
    }

    enum Persona: String, CaseIterable, Identifiable {
        case balanced, tutor, concise, creative, coding
        var id: String { rawValue }
        var title: String {
            switch self {
            case .balanced: return "Balanced assistant"
            case .tutor: return "Study tutor"
            case .concise: return "Concise helper"
            case .creative: return "Creative partner"
            case .coding: return "Coding coach"
            }
        }
        var instruction: String {
            switch self {
            case .balanced: return "Be helpful, clear, and balanced. Adapt detail to the user's question."
            case .tutor: return "Act as a patient study tutor. Explain ideas step by step, use simple examples, and help the learner understand rather than simply giving unexplained answers."
            case .concise: return "Prefer short, direct answers. Put the answer first and add detail only when it is useful."
            case .creative: return "Help brainstorm original ideas. Offer a few distinct directions and explain the trade-offs without being overbearing."
            case .coding: return "Act as a careful coding coach. Explain the root cause, make minimal verified changes, and never claim code was tested unless it was actually tested."
            }
        }
    }

    private let defaults = UserDefaults.standard

    @Published var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var accent: Accent { didSet { defaults.set(accent.rawValue, forKey: "accent") } }
    @Published var reduceAnimations: Bool { didSet { defaults.set(reduceAnimations, forKey: "reduceAnimations") } }
    @Published var temperature: Double { didSet { defaults.set(temperature, forKey: "temperature") } }
    @Published var maxTokens: Int { didSet { defaults.set(maxTokens, forKey: "maxTokens") } }
    @Published var systemInstructions: String { didSet { defaults.set(systemInstructions, forKey: "systemInstructions.v2") } }
    @Published var contextBudget: Int { didSet { defaults.set(contextBudget, forKey: "contextBudget") } }
    @Published var localOnly: Bool { didSet { defaults.set(localOnly, forKey: "localOnly") } }
    @Published var persona: Persona { didSet { defaults.set(persona.rawValue, forKey: "blm.persona") } }
    @Published var memoryEnabled: Bool { didSet { defaults.set(memoryEnabled, forKey: "blm.memoryEnabled") } }
    @Published var memoryNotes: String { didSet { defaults.set(memoryNotes, forKey: "blm.memoryNotes") } }
    @Published var aiAppControlEnabled: Bool { didSet { defaults.set(aiAppControlEnabled, forKey: "blm.aiAppControlEnabled") } }
    @Published var autoOffloadModels: Bool { didSet { defaults.set(autoOffloadModels, forKey: "blm.autoOffloadModels") } }
    @Published var keepScreenAwakeDuringAIWork: Bool {
        didSet {
            defaults.set(keepScreenAwakeDuringAIWork, forKey: "blm.keepScreenAwakeDuringAIWork")
            ActivityIdleTimer.shared.setEnabled(keepScreenAwakeDuringAIWork)
        }
    }

    init() {
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .dark
        accent = Accent(rawValue: defaults.string(forKey: "accent") ?? "") ?? .silver
        reduceAnimations = defaults.bool(forKey: "reduceAnimations")
        temperature = defaults.object(forKey: "temperature") as? Double ?? 0.7
        maxTokens = defaults.object(forKey: "maxTokens") as? Int ?? 1024
        systemInstructions = defaults.string(forKey: "systemInstructions.v2")
            ?? "You are {model}, a helpful, concise assistant running privately on this iPad. Do not claim to be a person, an organization, or a real individual."
        contextBudget = defaults.object(forKey: "contextBudget") as? Int ?? 6000
        localOnly = defaults.bool(forKey: "localOnly")
        persona = Persona(rawValue: defaults.string(forKey: "blm.persona") ?? "balanced") ?? .balanced
        memoryEnabled = defaults.bool(forKey: "blm.memoryEnabled")
        memoryNotes = defaults.string(forKey: "blm.memoryNotes") ?? ""
        aiAppControlEnabled = defaults.object(forKey: "blm.aiAppControlEnabled") as? Bool ?? true
        autoOffloadModels = defaults.object(forKey: "blm.autoOffloadModels") as? Bool ?? true
        keepScreenAwakeDuringAIWork = defaults.object(forKey: "blm.keepScreenAwakeDuringAIWork") as? Bool ?? true
        ActivityIdleTimer.shared.setEnabled(keepScreenAwakeDuringAIWork)
    }
}
