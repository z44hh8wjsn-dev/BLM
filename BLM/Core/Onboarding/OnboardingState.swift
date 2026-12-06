import Foundation

/// The device the user says they use. Saved on this iPad only.
enum SetupDevice: String, CaseIterable, Identifiable, Codable {
    case iPad
    case iPhone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iPad: return "iPad"
        case .iPhone: return "iPhone"
        }
    }
}

/// Tracks whether first-launch setup is finished. The setup screen shows until it is completed,
/// and again after `reset()`.
@MainActor
final class OnboardingState: ObservableObject {
    private enum Keys {
        static let completed = "blm.onboarding.completed"
        static let device = "blm.onboarding.device"
        static let walkthroughComplete = "blm.onboarding.walkthroughComplete"
    }

    @Published private(set) var isComplete: Bool
    @Published private(set) var device: SetupDevice?
    @Published private(set) var shouldShowWalkthrough: Bool

    init() {
        let defaults = UserDefaults.standard
        let completed = defaults.bool(forKey: Keys.completed)
        isComplete = completed
        device = defaults.string(forKey: Keys.device).flatMap(SetupDevice.init(rawValue:))
        shouldShowWalkthrough = completed && !defaults.bool(forKey: Keys.walkthroughComplete)
    }

    /// Saves the chosen device and completes setup.
    func complete(with device: SetupDevice) {
        let defaults = UserDefaults.standard
        defaults.set(device.rawValue, forKey: Keys.device)
        defaults.set(true, forKey: Keys.completed)
        defaults.set(false, forKey: Keys.walkthroughComplete)
        self.device = device
        isComplete = true
        shouldShowWalkthrough = true
    }

    /// Marks the guided tour as complete and allows the main workspace to open.
    func finishWalkthrough() {
        UserDefaults.standard.set(true, forKey: Keys.walkthroughComplete)
        shouldShowWalkthrough = false
    }

    /// Reopens the walkthrough from Settings or the Home checklist.
    func startWalkthrough() {
        UserDefaults.standard.set(false, forKey: Keys.walkthroughComplete)
        shouldShowWalkthrough = true
    }

    /// Shows the device selection screen again. The saved device is kept until setup is completed again.
    func reset() {
        UserDefaults.standard.set(false, forKey: Keys.completed)
        isComplete = false
        shouldShowWalkthrough = false
    }
}
