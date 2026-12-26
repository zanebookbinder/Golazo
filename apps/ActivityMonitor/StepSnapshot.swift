import Foundation
import GoalKit
import HealthKit

/// Saves today's hourly steps to the inbox while the phone is in use. The iPhone can only read Health
/// while unlocked, and these extension callbacks are among the few times the app gets to run then.
/// At most every 5 minutes, and given 5 seconds: the crossing it came with is already saved.
enum StepSnapshot {
    private static let lastKey = "stepSnapshotAt"
    private static let interval: TimeInterval = 5 * 60

    private final class Box: @unchecked Sendable {
        var metrics: [Metric] = []
        var failure: String?
    }

    static func saveIfDue() {
        let now = Date.now.timeIntervalSince1970
        guard HKHealthStore.isHealthDataAvailable(),
              now - AppGroup.defaults.double(forKey: lastKey) >= interval else { return }
        AppGroup.defaults.set(now, forKey: lastKey)

        let ownerId = MonitoringSettings.ownerId
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                box.metrics = try await HourlySteps.read(day: .today(), ownerId: ownerId, store: HKHealthStore())
            } catch {
                box.failure = error.localizedDescription
            }
            done.signal()
        }
        guard done.wait(timeout: .now() + 5) == .success else {
            EventLog.append(.info, "Step snapshot timed out")
            return
        }
        if let failure = box.failure {
            EventLog.append(.info, "Step snapshot failed: \(failure)")
        } else if !box.metrics.isEmpty {
            AppGroup.inbox.append(box.metrics)
            EventLog.append(.info, "Saved \(Int(box.metrics.reduce(0) { $0 + $1.value })) steps for upload")
        }
    }
}
