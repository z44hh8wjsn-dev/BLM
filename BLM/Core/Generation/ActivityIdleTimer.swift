import UIKit

/// Coordinates the iPad auto-lock setting across chat and Agent Mode. A screen-awake
/// lease remains active until every AI task releases its own activity flag.
@MainActor
final class ActivityIdleTimer {
    static let shared = ActivityIdleTimer()

    private var activeSources: Set<String> = []
    private var enabled = true

    private init() {}

    func setEnabled(_ value: Bool) {
        enabled = value
        refresh()
    }

    func setActive(_ source: String, isActive: Bool) {
        if isActive {
            activeSources.insert(source)
        } else {
            activeSources.remove(source)
        }
        refresh()
    }

    private func refresh() {
        UIApplication.shared.isIdleTimerDisabled = enabled && !activeSources.isEmpty
    }
}
