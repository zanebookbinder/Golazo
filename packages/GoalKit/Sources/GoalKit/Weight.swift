import Foundation

/// The daily weight log. One entry per day (a morning weight), stored as a Metric so it syncs like
/// everything else. Always kept in kilograms; shown in the user's unit.
public enum Weight {
    public static let poundsPerKilogram = 2.20462262

    public enum Unit: String, CaseIterable, Sendable {
        case lb, kg

        public func display(_ kilograms: Double) -> Double {
            self == .lb ? kilograms * Weight.poundsPerKilogram : kilograms
        }

        public func kilograms(_ value: Double) -> Double {
            self == .lb ? value / Weight.poundsPerKilogram : value
        }

        public func format(_ kilograms: Double) -> String {
            String(format: "%.1f %@", display(kilograms), rawValue)
        }
    }

    public static func id(_ day: DayKey) -> String { "weight:\(day.rawValue)" }

    public static func entry(_ kilograms: Double, on day: DayKey, ownerId: String, at date: Date = .now) -> Metric {
        Metric(id: id(day), ownerId: ownerId, date: day, type: .weight, source: .manual, value: kilograms, recordedAt: date)
    }

    /// Removing an entry keeps a tombstone so the removal syncs.
    public static func removal(on day: DayKey, ownerId: String) -> Metric {
        Metric(id: id(day), ownerId: ownerId, date: day, type: .weight, source: .manual, value: 0,
               detail: [MetricKind.key: MetricKind.overrideCleared])
    }

    /// Every day's weight in kg, oldest first.
    public static func entries(_ metrics: some Collection<Metric>) -> [(day: DayKey, kilograms: Double)] {
        metrics
            .filter { $0.type == .weight && $0.detail?[MetricKind.key] != MetricKind.overrideCleared && $0.value > 0 }
            .map { ($0.date, $0.value) }
            .sorted { $0.0 < $1.0 }
    }
}

/// The morning "finalize yesterday" snapshot: whether yesterday's screen time and pickups still need
/// their final numbers.
public enum MorningFinalize {
    /// Goals whose final numbers come from the Yesterday snapshot.
    public static let types: Set<GoalType> = [.screenTime, .pickups]

    /// True if any of those goals applied yesterday.
    public static func isNeeded(goals: [Goal], yesterday: DayKey, calendar: Calendar = .current) -> Bool {
        goals.contains { types.contains($0.type) && $0.applies(on: yesterday, calendar: calendar) }
    }

    /// Finalized by a snapshot of yesterday taken after its midnight, or by correcting each of
    /// yesterday's screen time and pickups by hand.
    public static func isDone(metrics: some Collection<Metric>, goals: [Goal], yesterday: DayKey, calendar: Calendar = .current) -> Bool {
        let end = yesterday.end(calendar: calendar)
        if metrics.contains(where: { $0.date == yesterday && $0.source == .snapshot && $0.recordedAt >= end }) { return true }
        let needed = goals.filter { types.contains($0.type) && $0.applies(on: yesterday, calendar: calendar) }
        return !needed.isEmpty && needed.allSatisfy { goal in
            metrics.contains { $0.id == MetricKind.overrideId(goal.type, yesterday) && $0.detail?[MetricKind.key] != MetricKind.overrideCleared }
        }
    }
}
