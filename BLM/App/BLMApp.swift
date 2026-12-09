import SwiftUI
import UIKit

@main
struct BLMApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var router: AppRouter
    @StateObject private var store: ConversationStore
    @StateObject private var models: ModelManager
    @StateObject private var booster: AIBooster
    @StateObject private var generation: GenerationService
    @StateObject private var agentChats: AgentChatStore
    @StateObject private var orchestrator: AgentOrchestrator
    @StateObject private var speech = SpeechService()
    @StateObject private var agent = AgentSettings()
    @StateObject private var onboarding = OnboardingState()

    init() {
        let settings = AppSettings()
        let router = AppRouter()
        let engine = InferenceEngine()
        let store = ConversationStore()
        let models = ModelManager()
        let booster = AIBooster()
        let generation = GenerationService(store: store, models: models, settings: settings,
                                           engine: engine, booster: booster, router: router)
        let agentChats = AgentChatStore()
        let orchestrator = AgentOrchestrator(models: models, chats: agentChats, generation: generation)
        _settings = StateObject(wrappedValue: settings)
        _router = StateObject(wrappedValue: router)
        _store = StateObject(wrappedValue: store)
        _models = StateObject(wrappedValue: models)
        _booster = StateObject(wrappedValue: booster)
        _generation = StateObject(wrappedValue: generation)
        _agentChats = StateObject(wrappedValue: agentChats)
        _orchestrator = StateObject(wrappedValue: orchestrator)
    }

    var body: some Scene {
        WindowGroup {
            AutoScreenFitter {
                if !onboarding.isComplete {
                    DeviceSetupView()
                } else if onboarding.shouldShowWalkthrough {
                    FirstRunWalkthroughView()
                } else {
                    RootView()
                }
            }
                .environmentObject(settings)
                .environmentObject(router)
                .environmentObject(store)
                .environmentObject(models)
                .environmentObject(booster)
                .environmentObject(generation)
                .environmentObject(agentChats)
                .environmentObject(orchestrator)
                .environmentObject(speech)
                .environmentObject(agent)
                .environmentObject(onboarding)
                .preferredColorScheme(settings.appearance.colorScheme)
                .tint(settings.accent.color)
                .onAppear { models.localOnlyMode = settings.localOnly }
                .onChange(of: settings.localOnly) { _, value in models.localOnlyMode = value }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    generation.handleMemoryWarning()
                }
        }
    }
}
