import Foundation

/// Football-flavored cheers for a perfect day, the morning after.
public enum Celebration: String, Sendable, CaseIterable {
    /// Three perfect days in a row (yesterday plus the two before).
    case hatTrick
    /// Every goal done yesterday.
    case goooool

    public var title: String {
        switch self {
        case .hatTrick: "Hat trick!"
        case .goooool: "GOOOOOL!"
        }
    }

    public var message: String {
        switch self {
        case .hatTrick: "Three perfect days in a row."
        case .goooool: "Every goal done yesterday."
        }
    }

    public var symbol: String {
        switch self {
        case .hatTrick: "trophy.fill"
        case .goooool: "soccerball"
        }
    }
}

public enum Celebrations {
    /// The cheer for a finished day (shown the morning after), or nil. Every goal that applied must be
    /// confirmed completed: in-progress or unanswered goals don't count. `summary` looks up a result.
    public static func best(for day: DayKey, goals: [Goal], calendar: Calendar = .current,
                            summary: (Goal, DayKey) -> DaySummary?) -> Celebration? {
        guard perfect(day, goals: goals, summary: summary) else { return nil }
        let previous = [1, 2].map { day.adding(days: -$0, calendar: calendar) }
        if previous.allSatisfy({ perfect($0, goals: goals, summary: summary) }) { return .hatTrick }
        return .goooool
    }

    /// Every goal that applies is completed. Needs at least one goal.
    static func perfect(_ day: DayKey, goals: [Goal], summary: (Goal, DayKey) -> DaySummary?) -> Bool {
        var counted = 0
        for goal in goals where goal.active {
            switch summary(goal, day)?.status {
            case .off: continue
            case .hit: counted += 1
            default: return false
            }
        }
        return counted > 0
    }
}
