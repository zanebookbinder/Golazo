import Foundation
import GoalKit
import HealthKit

/// A day's steps in hourly buckets, as Metrics with deterministic ids ("steps:<day>T<hour>"). Shared
/// by the apps' HealthCollector and the Screen Time extension.
enum HourlySteps {
    /// The statistics query de-duplicates iPhone and Watch samples.
    static func read(day: DayKey, ownerId: String, store: HKHealthStore) async throws -> [Metric] {
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(
                type: HKQuantityType(.stepCount),
                predicate: HKQuery.predicateForSamples(withStart: day.start(), end: day.end(), options: .strictStartDate)),
            options: .cumulativeSum,
            anchorDate: day.start(),
            intervalComponents: DateComponents(hour: 1)
        )
        let collection = try await query.result(for: store)
        var metrics: [Metric] = []
        collection.enumerateStatistics(from: day.start(), to: min(day.end(), .now)) { statistics, _ in
            guard let sum = statistics.sumQuantity() else { return }
            let hour = Calendar.current.component(.hour, from: statistics.startDate)
            metrics.append(Metric(
                id: "steps:\(day.rawValue)T\(String(format: "%02d", hour))", ownerId: ownerId, date: day, type: .steps,
                source: .healthKit, value: sum.doubleValue(for: .count()), recordedAt: statistics.endDate,
                detail: [MetricKind.key: MetricKind.hourlySteps, "hour": String(hour)]
            ))
        }
        return metrics
    }
}
