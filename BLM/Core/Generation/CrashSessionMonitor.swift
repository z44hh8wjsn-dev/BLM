import Combine
import Foundation
import MetricKit
import UIKit

/// Receives OS-generated crash reports when iPadOS makes them available. MetricKit
/// diagnostics are delayed system reports, not a real-time crash callback.
final class CrashMetricSubscriber: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashMetricSubscriber()
    static let reportKey = "blm.metricKit.latestCrashReport"

    private override init() { super.init() }

    func start() {
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = payloads.flatMap { payload -> [String] in
            (payload.crashDiagnostics ?? []).map { crash in
                let stackData = crash.callStackTree.jsonRepresentation()
                let stack = String(data: stackData, encoding: .utf8) ?? "Call-stack details were unavailable."
                return """
                MetricKit crash diagnostic
                Report period ended: \(ISO8601DateFormatter().string(from: payload.timeStampEnd))
                Termination reason: \(crash.terminationReason)
                Signal: \(crash.signal?.intValue.description ?? "Unknown")
                Exception type: \(crash.exceptionType?.intValue.description ?? "Unknown")
                Exception code: \(crash.exceptionCode?.intValue.description ?? "Unknown")

                Call stack:
                \(String(stack.prefix(12_000)))
                """
            }
        }
        guard !reports.isEmpty else { return }
        UserDefaults.standard.set(reports.joined(separator: "\n\n---\n\n"),
                                  forKey: Self.reportKey)
        NotificationCenter.default.post(name: .blmCrashDiagnosticAvailable, object: nil)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {}
}

extension Notification.Name {
    static let blmCrashDiagnosticAvailable = Notification.Name("blm.crashDiagnosticAvailable")
}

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

        notificationToken = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [defaults, activeKey] _ in
            defaults.set(false, forKey: activeKey)
        }

        NotificationCenter.default.addObserver(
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
