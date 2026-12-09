import Combine
import Foundation
import UIKit

/// Tracks unclean session exits and surfaces real OS crash diagnostics when MetricKit
/// delivers them. iPadOS may deliver a crash report after relaunch rather than immediately.
@MainActor
final class CrashSessionMonitor: ObservableObject {
    @Published var showRecoveryNotice = false
    private let defaults = UserDefaults.standard
    private let activeKey = "blm.session.active.v1"
    private let startedKey = "blm.session.startedAt.v1"
    private var terminationToken: NSObjectProtocol?
    private var metricToken: NSObjectProtocol?
    private(set) var diagnostics: String

    init() {
        let wasActive = defaults.bool(forKey: activeKey)
        let previousStart = defaults.string(forKey: startedKey) ?? "Unavailable"
        let now = ISO8601DateFormatter().string(from: Date())
        let fallback = [
            "BLM session diagnostic",
            "Previous session start: \(previousStart)",
            "Detected at: \(now)",
            "The previous process did not record a normal termination.",
            "This can indicate a crash, force-quit, device restart, or iPadOS memory-pressure termination. It does not prove which event occurred."
        ].joined(separator: "\n")
        diagnostics = defaults.string(forKey: CrashMetricSubscriber.reportKey) ?? fallback
        showRecoveryNotice = wasActive || defaults.string(forKey: CrashMetricSubscriber.reportKey) != nil
        defaults.set(true, forKey: activeKey)
        defaults.set(now, forKey: startedKey)

        terminationToken = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [defaults, activeKey] _ in
            defaults.set(false, forKey: activeKey)
        }

        metricToken = NotificationCenter.default.addObserver(
            forName: .blmCrashDiagnosticAvailable,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.loadMetricKitReport() }
        }
        CrashMetricSubscriber.shared.start()
    }

    var recoveryDraft: AutoBugReportDraft {
        let hasSystemCrash = diagnostics.contains("MetricKit crash diagnostic")
        return AutoBugReportDraft(
            title: hasSystemCrash ? "Crash diagnostic received from iPadOS" : "BLM may have exited unexpectedly",
            details: diagnostics,
            screenName: "App recovery"
        )
    }

    func copyDiagnostics() {
        UIPasteboard.general.string = diagnostics
    }

    private func loadMetricKitReport() {
        guard let report = defaults.string(forKey: CrashMetricSubscriber.reportKey), !report.isEmpty else { return }
        diagnostics = report
        showRecoveryNotice = true
    }
}
