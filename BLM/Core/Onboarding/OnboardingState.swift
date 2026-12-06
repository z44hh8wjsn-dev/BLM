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
    }

    @Published private(set) var isComplete: Bool
    @Published private(set) var device: SetupDevice?

    init() {
        let defaults = UserDefaults.standard
        isComplete = defaults.bool(forKey: Keys.completed)
        device = defaults.string(forKey: Keys.device).flatMap(SetupDevice.init(rawValue:))
    }

    /// Saves the chosen device and completes setup.
    func complete(with device: SetupDevice) {
        let defaults = UserDefaults.standard
        defaults.set(device.rawValue, forKey: Keys.device)
        defaults.set(true, forKey: Keys.completed)
        self.device = device
        isComplete = true
    }

    /// Shows the setup screen again on the next render. The saved device is kept until setup is completed again.
    func reset() {
        UserDefaults.standard.set(false, forKey: Keys.completed)
        isComplete = false
    }
}
