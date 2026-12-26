import GoalKit
import SwiftUI

extension AppModel {
    /// Days with recap questions to show: yesterday, if anything's unanswered. Questions are asked
    /// the morning after, never the same night.
    var questionDays: [DayKey] {
        questions(for: yesterday).isEmpty ? [] : [yesterday]
    }

    func questions(for day: DayKey) -> [GoalType] {
        GoalEvaluator.questions(for: data.summaries(for: day))
            .sorted { GoalType.allCases.firstIndex(of: $0)! < GoalType.allCases.firstIndex(of: $1)! }
    }
}

/// The morning-after questions for one day, as sections at the top of the Golazo page. Answering one records it
/// (as a manual result, the same as correcting the goal's page) and the question goes away.
struct QuestionsCard: View {
    @Environment(AppModel.self) private var model
    var day: DayKey

    var body: some View {
        ForEach(model.questions(for: day), id: \.self) { type in
            Section {
                HStack(spacing: 6) {
                    button(type, yes: true)
                    button(type, yes: false)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Yesterday: \(question(for: type))")
                    .lineLimit(2)
            }
        }
    }

    private func question(for type: GoalType) -> String {
        let goal = model.data.goals.first { $0.type == type }
        switch type {
        case .overeating: return "Did you over-eat?"
        case .pickups: return "Under \(Int(goal?.target ?? 0)) pickups?"
        case .wakeup: return "Up by \(GoalFormat.clock(minutesAfterMidnight: (goal?.target ?? 0) + GoalEvaluator.wakeupToleranceMinutes))?"
        case .phoneBeforeBed: return "Phone down \(Int(goal?.target ?? 30)) min before sleep?"
        default: return type.title
        }
    }

    private func button(_ type: GoalType, yes: Bool) -> some View {
        Button {
            Task { await model.answer(type, yes: yes, day: day) }
        } label: {
            Text(yes ? "Yes" : "No")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("\(type.rawValue)-\(yes ? "yes" : "no")")
    }
}

extension AppModel {
    /// Yesterday's cheer, once every goal is confirmed completed (e.g. after the morning snapshot and
    /// the over-eating answer).
    var celebration: Celebration? {
        Celebrations.best(for: yesterday, goals: data.activeGoals) { goal, day in data.summary(goalId: goal.id, day: day) }
    }
}

/// "GOOOOOL!" or "Hat trick!" at the top of the Golazo page, the day after a perfect day.
struct CelebrationBanner: View {
    var celebration: Celebration

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: celebration.symbol)
                .font(.title2)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(celebration.title)
                    .font(.title3.weight(.heavy))
                Text(celebration.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
