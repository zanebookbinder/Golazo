import Foundation
import Testing
@testable import GoalKit

struct CalorieBlockTests {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        c.firstWeekday = 2 // Monday
        return c
    }()

    // Block starts Mon 2027-01-04; "today" is Wed 2027-01-06.
    let today = DayKey(rawValue: "2027-01-06")!

    func workout(_ day: String, activityType: Int, minutes: Double) -> Metric {
        Metric(id: "workout:\(day):\(activityType)", ownerId: "u", date: DayKey(rawValue: day)!,
               type: .workout, source: .healthKit, value: minutes,
               detail: [MetricKind.key: MetricKind.workout, "activityType": String(activityType)])
    }

    @Test func cardioCountsBasketballCyclingRunningOnly() {
        let metrics = [
            workout("2027-01-04", activityType: 6, minutes: 90),   // basketball
            workout("2027-01-05", activityType: 13, minutes: 45),  // cycling
            workout("2027-01-06", activityType: 52, minutes: 60),  // walking: excluded
            workout("2027-01-06", activityType: 37, minutes: 30),  // running
        ]
        let stats = CalorieBlockStats.compute(calorieDays: [], metrics: metrics, today: today, calendar: calendar)
        #expect(stats.cardioMinutesThisWeek == 165)
        #expect(stats.cardioProgress == 1)
        #expect(stats.dayNumber == 3)
        #expect(stats.averageDeficit == nil)
    }

    @Test func averageDeficitUsesPushedDaysUpToToday() {
        let days = [
            CalorieDay(ownerId: "u", date: DayKey(rawValue: "2027-01-04")!, netKcal: -600),
            CalorieDay(ownerId: "u", date: DayKey(rawValue: "2027-01-05")!, netKcal: -400),
            CalorieDay(ownerId: "u", date: DayKey(rawValue: "2027-01-07")!, netKcal: -2000), // future: ignored
            CalorieDay(ownerId: "u", date: DayKey(rawValue: "2027-01-03")!, netKcal: -2000), // before block: ignored
        ]
        let stats = CalorieBlockStats.compute(calorieDays: days, metrics: [], today: today, calendar: calendar)
        #expect(stats.deficitDays == 2)
        #expect(stats.averageDeficit == 500)
        #expect(stats.deficitInBand)
    }

    @Test func pushedCardioCoversPrunedMetricsWithoutDoubleCounting() {
        let days = [CalorieDay(ownerId: "u", date: DayKey(rawValue: "2027-01-04")!, cardioMinutes: 90)]
        let metrics = [workout("2027-01-04", activityType: 6, minutes: 90)]
        let stats = CalorieBlockStats.compute(calorieDays: days, metrics: metrics, today: today, calendar: calendar)
        #expect(stats.cardioMinutesThisWeek == 90)
    }
}
