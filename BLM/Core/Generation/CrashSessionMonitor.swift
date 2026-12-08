import Combine
import Foundation
import UIKit

@MainActor
final class CrashSessionMonitor: ObservableObject {
    @Published var showRecoveryNotice = false
    private let defaults = UserDefaults.standard
    private let activeKey = "blm.session.active.v1"
    private let startedKey = "blm.session.startedAt.v1"
    private var notificationToken: NSObjectProtocol?
    private(set) var diagnostics: String

    init() {
        let wasActive = defaults.bool(forKey: activeKey)
        let previousStart = defaults.string(forKey: startedKey) ?? "Unavailable"
        let now = ISO8601DateFormatter().string(from: Date())
        diagnostics = [
            "BLM session diagnostic",
            "Previous session start: \(previousStart)",
            "Detected at: \(now)",
            "The previous process did not record a normal termination.",
            "This may indicate a crash or memory-pressure termination; it does not prove either."
        ].joined(separator: "\n")
        showRecoveryNotice = wasActive
        defaults.set(true, forKey: activeKey)
        defaults.set(now, forKey: startedKey)
        notificationToken = NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [defaults, activeKey] _ in
            defaults.set(false, forKey: activeKey)
        }
    }

    func copyDiagnostics() {
        UIPasteboard.general.string = diagnostics
    }
}
