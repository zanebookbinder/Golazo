import Foundation

/// One day's calorie summary, pushed nightly by Muse from the Calorie Tracker space
/// (see `upsertCalorieDay` in the backend). The apps only read these.
public struct CalorieDay: Codable, Hashable, Sendable, Identifiable {
    public var ownerId: String
    public var date: DayKey
    public var intakeKcal: Double?
    public var activeKcal: Double?
    public var basalKcal: Double?
    /// intake − (active + basal); negative is a deficit.
    public var netKcal: Double?
    public var cardioMinutes: Double?
    public var updatedAt: Date

    public init(ownerId: String, date: DayKey, intakeKcal: Double? = nil, activeKcal: Double? = nil,
                basalKcal: Double? = nil, netKcal: Double? = nil, cardioMinutes: Double? = nil,
                updatedAt: Date = .now) {
        self.ownerId = ownerId
        self.date = date
        self.intakeKcal = intakeKcal
        self.activeKcal = activeKcal
        self.basalKcal = basalKcal
        self.netKcal = netKcal
        self.cardioMinutes = cardioMinutes
        self.updatedAt = updatedAt
    }

    public var id: String { date.rawValue }

    /// Positive when in deficit.
    public var deficitKcal: Double? { netKcal.map { -$0 } }
}

/// Which workouts count as cardio for the block: basketball, cycling, running.
/// Raw values are `HKWorkoutActivityType` (basketball 6, cycling 13, running 37), stored in
/// workout metrics' `activityType` detail by HealthCollector.
public enum CardioRules {
    public static let activityTypes: Set<Int> = [6, 13, 37]
    public static let activityNames: Set<String> = ["Basketball", "Cycling", "Running"]

    public static func counts(_ metric: Metric) -> Bool {
        guard metric.type == .workout, metric.detail?[MetricKind.key] == MetricKind.workout else { return false }
        if let raw = metric.detail?["activityType"].flatMap(Int.init) {
            return activityTypes.contains(raw)
        }
        return activityNames.contains(metric.detail?["activity"] ?? "")
    }

    /// Cardio minutes per day from local workout metrics.
    public static func minutesByDay(_ metrics: [Metric]) -> [DayKey: Double] {
        var byDay: [DayKey: Double] = [:]
        for metric in metrics where counts(metric) {
            byDay[metric.date, default: 0] += metric.value
        }
        return byDay
    }
}

/// The Jan 4 – Feb 11, 2027 block: 120 minutes of cardio a week and an average calorie
/// deficit of 500–750 a day. Deliberately not a `GoalType`: both targets are aggregates
/// (weekly / block average), not per-day results, so they don't fit DaySummary evaluation.
/// The targets live here; edit them (and the dates) to run another block.
public enum CalorieBlock {
    public static let start = DayKey(rawValue: "2027-01-04")!
    public static let end = DayKey(rawValue: "2027-02-11")!
    public static let weeklyCardioTargetMinutes: Double = 120
    public static let deficitBand: ClosedRange<Double> = 500...750

    public static func contains(_ day: DayKey) -> Bool { day >= start && day <= end }
}

public struct CalorieBlockStats: Sendable {
    /// Cardio minutes in the calendar week containing today, clipped to the block.
    public var cardioMinutesThisWeek: Double = 0
    public var weeklyCardioTarget: Double = CalorieBlock.weeklyCardioTargetMinutes
    /// Mean daily deficit over block days with a pushed net, up to today.
    public var averageDeficit: Double?
    public var deficitDays = 0
    public var deficitBand: ClosedRange<Double> = CalorieBlock.deficitBand
    /// 1-based day of the block, 0 before it starts, clamped to its length.
    public var dayNumber = 0
    public var totalDays = 0

    public var cardioProgress: Double {
        weeklyCardioTarget > 0 ? min(1, cardioMinutesThisWeek / weeklyCardioTarget) : 0
    }

    /// 0…1 against the bottom of the band; over the top still reads full (see `deficitInBand`).
    public var deficitProgress: Double {
        guard let averageDeficit, deficitBand.lowerBound > 0 else { return 0 }
        return min(1, max(0, averageDeficit / deficitBand.lowerBound))
    }

    public var deficitInBand: Bool {
        averageDeficit.map { deficitBand.contains($0) } ?? false
    }

    /// `calorieDays` are the pushed summaries; `metrics` are local workout metrics. A day's
    /// cardio minutes are the larger of the two sources, so a workout recorded on the Watch
    /// counts before the nightly push, and the push covers days whose metrics were pruned.
    public static func compute(calorieDays: [CalorieDay], metrics: [Metric], today: DayKey = .today(),
                               calendar: Calendar = .current) -> CalorieBlockStats {
        var stats = CalorieBlockStats()
        let blockDays = DayKey.range(CalorieBlock.start, through: CalorieBlock.end, calendar: calendar)
        stats.totalDays = blockDays.count
        stats.dayNumber = today < CalorieBlock.start ? 0
            : min(DayKey.range(CalorieBlock.start, through: today, calendar: calendar).count, blockDays.count)

        let pushed = Dictionary(calorieDays.filter { CalorieBlock.contains($0.date) }.map { ($0.date, $0) },
                                uniquingKeysWith: { a, b in a.updatedAt > b.updatedAt ? a : b })
        let localCardio = CardioRules.minutesByDay(metrics)

        let week = Set(today.week(calendar: calendar))
        for day in blockDays where week.contains(day) {
            stats.cardioMinutesThisWeek += max(localCardio[day] ?? 0, pushed[day]?.cardioMinutes ?? 0)
        }

        let deficits = blockDays.filter { $0 <= today }.compactMap { pushed[$0]?.deficitKcal }
        stats.deficitDays = deficits.count
        stats.averageDeficit = deficits.isEmpty ? nil : deficits.reduce(0, +) / Double(deficits.count)
        return stats
    }
}
