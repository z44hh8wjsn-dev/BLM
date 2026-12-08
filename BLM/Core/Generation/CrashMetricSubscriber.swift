import Foundation
import MetricKit

/// Stores the crash diagnostics that iPadOS makes available after a crash.
/// MetricKit delivery is system-controlled and may be delayed; it cannot catch
/// a process crash synchronously while the crashed process is running.
final class CrashMetricSubscriber: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashMetricSubscriber()
    static let reportKey = "blm.metricKit.latestCrashReport"

    private var isRegistered = false

    private override init() { super.init() }

    func start() {
        guard !isRegistered else { return }
        isRegistered = true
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
        UserDefaults.standard.set(reports.joined(separator: "\n\n---\n\n"), forKey: Self.reportKey)
        NotificationCenter.default.post(name: .blmCrashDiagnosticAvailable, object: nil)
    }

    func didReceive(_ payloads: [MXMetricPayload]) {}
}

extension Notification.Name {
    static let blmCrashDiagnosticAvailable = Notification.Name("blm.crashDiagnosticAvailable")
}
