import SwiftUI
import UIKit

@main
struct BLMApp: App {
    @StateObject private var settings: AppSettings
    @StateObject private var router: AppRouter
    @StateObject private var store: ConversationStore
    @StateObject private var models: ModelManager
    @StateObject private var generation: GenerationService
    @StateObject private var speech = SpeechService()
    @StateObject private var agent = AgentSettings()

    init() {
        let settings = AppSettings()
        let engine = InferenceEngine()
        let store = ConversationStore()
        let models = ModelManager()
        _settings = StateObject(wrappedValue: settings)
        _router = StateObject(wrappedValue: AppRouter())
        _store = StateObject(wrappedValue: store)
        _models = StateObject(wrappedValue: models)
        _generation = StateObject(wrappedValue: GenerationService(
            store: store, models: models, settings: settings, engine: engine))
    }

    var body: some Scene {
        WindowGroup {
            AutoScreenFitter {
                RootView()
            }
                .environmentObject(settings)
                .environmentObject(router)
                .environmentObject(store)
                .environmentObject(models)
                .environmentObject(generation)
                .environmentObject(speech)
                .environmentObject(agent)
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
