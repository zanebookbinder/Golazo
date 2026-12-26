import Foundation
import Testing
@testable import GoalKit

struct WeightTests {
    let day = DayKey(rawValue: "2026-09-29")!

    @Test func entriesAreKilogramsAndRemovalsDisappear() {
        let a = Weight.entry(80, on: day.adding(days: -1), ownerId: "u")
        let b = Weight.entry(79.5, on: day, ownerId: "u")
        #expect(Weight.entries([b, a]).map(\.kilograms) == [80, 79.5])
        #expect(Weight.entries([a, Weight.removal(on: day, ownerId: "u")]).count == 1)
        #expect(Weight.Unit.lb.format(80) == "176.4 lb")
        #expect(abs(Weight.Unit.lb.kilograms(176.37) - 80) < 0.01)
    }

    @Test func morningFinalizeNeedsAPostMidnightSnapshot() {
        let goals = Goal.defaults(ownerId: "u")
        let yesterday = day.adding(days: -1)
        let evening = Metric(id: "s1", ownerId: "u", date: yesterday, type: .screenTime, source: .snapshot, value: 100,
                             recordedAt: yesterday.start().addingTimeInterval(21 * 3600))
        #expect(MorningFinalize.isNeeded(goals: goals, yesterday: yesterday))
        #expect(!MorningFinalize.isDone(metrics: [evening], goals: goals, yesterday: yesterday))
        let morning = Metric(id: "s2", ownerId: "u", date: yesterday, type: .screenTime, source: .snapshot, value: 120,
                             recordedAt: day.start().addingTimeInterval(8 * 3600))
        #expect(MorningFinalize.isDone(metrics: [evening, morning], goals: goals, yesterday: yesterday))
    }

    @Test func notNeededWhenScreenGoalsAreOff() {
        let goals = Goal.defaults(ownerId: "u").map { goal -> Goal in
            var g = goal
            if MorningFinalize.types.contains(g.type) { g.active = false }
            return g
        }
        #expect(!MorningFinalize.isNeeded(goals: goals, yesterday: day))
    }
}
