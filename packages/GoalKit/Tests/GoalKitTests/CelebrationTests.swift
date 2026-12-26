import Foundation
import Testing
@testable import GoalKit

struct CelebrationTests {
    let yesterday = DayKey(rawValue: "2026-09-28")!
    let goals = Goal.defaults(ownerId: "u")

    func results(_ statuses: [GoalType: DayStatus], value: Double? = 10) -> [GoalType: DaySummary] {
        Dictionary(uniqueKeysWithValues: statuses.map { type, status in
            (type, DaySummary(ownerId: "u", date: yesterday, goalId: type.rawValue, goalType: type, status: status,
                              value: value, confidence: .exact))
        })
    }

    var perfect: [GoalType: DayStatus] {
        [.steps: .hit, .workout: .hit, .screenTime: .hit, .pickups: .hit, .overeating: .hit,
         .wakeup: .hit, .phoneBeforeBed: .hit]
    }

    @Test func goooolWhenEveryGoalIsConfirmed() {
        let day = results(perfect)
        #expect(Celebrations.best(for: yesterday, goals: goals) { goal, d in d == yesterday ? day[goal.type] : nil } == .goooool)
    }

    @Test func hatTrickAfterTwoPerfectDaysBefore() {
        var earlierStatuses = perfect
        earlierStatuses[.wakeup] = .off // weekend: doesn't count against it
        let day = results(perfect), earlier = results(earlierStatuses)
        #expect(Celebrations.best(for: yesterday, goals: goals) { goal, d in d == yesterday ? day[goal.type] : earlier[goal.type] } == .hatTrick)
    }

    @Test func nothingUntilEveryGoalIsConfirmed() {
        var statuses = perfect
        statuses[.screenTime] = .pending // not finalized yet
        let unsettled = results(statuses)
        #expect(Celebrations.best(for: yesterday, goals: goals) { goal, _ in unsettled[goal.type] } == nil)

        statuses = perfect
        statuses[.overeating] = .pending // not answered yet
        let unanswered = results(statuses)
        #expect(Celebrations.best(for: yesterday, goals: goals) { goal, _ in unanswered[goal.type] } == nil)

        statuses = perfect
        statuses[.pickups] = .missed
        let missed = results(statuses)
        #expect(Celebrations.best(for: yesterday, goals: goals) { goal, _ in missed[goal.type] } == nil)
    }
}
