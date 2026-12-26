import GoalKit
import SwiftUI

extension Double {
    var percent: String { formatted(.percent.precision(.fractionLength(0))) }
}

/// Compact challenge progress: name, day N of M, and overall completion.
struct ChallengeCard: View {
    var stats: ChallengeStats

    var body: some View {
        let challenge = stats.challenge
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(challenge.name, systemImage: "flag.checkered").font(.headline)
                Spacer()
                if let rate = stats.overallRate {
                    Text(rate.percent).font(.headline.monospacedDigit()).foregroundStyle(color(for: rate))
                }
            }
            Text(phaseText).font(.caption).foregroundStyle(.secondary)
            ProgressView(value: Double(challenge.dayNumber()), total: Double(max(challenge.totalDays(), 1)))
        }
    }

    private var phaseText: String {
        let c = stats.challenge
        switch c.phase() {
        case .upcoming: return "Starts \(c.start.start().formatted(.dateTime.month().day()))"
        case .active: return "Day \(c.dayNumber()) of \(c.totalDays()) · \(stats.perfectDays) perfect days"
        case .finished: return "Finished · \(stats.perfectDays) perfect days"
        }
    }
}

func color(for rate: Double) -> Color {
    rate >= 0.8 ? .green : (rate >= 0.5 ? .orange : .red)
}

/// Completion of each goal over the challenge.
struct ChallengeDetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if let stats = model.challengeStats() {
                Section {
                    ChallengeCard(stats: stats)
                    LabeledContent("Dates", value: "\(format(stats.challenge.start)) – \(format(stats.challenge.end))")
                }
                Section("Goals") {
                    ForEach(stats.goals) { goalStats in
                        GoalChallengeRow(stats: goalStats)
                    }
                }
                let weights = model.weights.filter { $0.day >= stats.challenge.start && $0.day <= stats.challenge.end }
                if model.tracksWeight, let first = weights.first, let last = weights.last, weights.count >= 2 {
                    Section("Weight") {
                        LabeledContent("Start", value: model.weightUnit.format(first.kilograms))
                        LabeledContent("Latest", value: model.weightUnit.format(last.kilograms))
                        let change = model.weightUnit.display(last.kilograms) - model.weightUnit.display(first.kilograms)
                        LabeledContent("Change", value: String(format: "%+.1f %@", change, model.weightUnit.rawValue))
                    }
                }
            } else {
                #if os(watchOS)
                Text("No challenge. Start one on your iPhone's Challenge page.").foregroundStyle(.secondary)
                #else
                Text("No challenge. Tap Start to set one up.").foregroundStyle(.secondary)
                #endif
            }
        }
        #if os(iOS)
        .navigationTitle("Challenge") // on the Watch it's a page, titled by the page view
        #endif
        .task { await model.loadChallengeHistory() }
    }

    private func format(_ day: DayKey) -> String {
        day.start().formatted(.dateTime.month(.abbreviated).day())
    }
}

struct GoalChallengeRow: View {
    var stats: GoalChallengeStats

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(stats.goal.type.title, systemImage: stats.goal.type.symbol)
                Spacer()
                Text(stats.rate?.percent ?? "–")
                    .font(.body.monospacedDigit().bold())
                    .foregroundStyle(stats.rate.map(color(for:)) ?? .secondary)
            }
            ProgressView(value: stats.rate ?? 0)
                .tint(stats.rate.map(color(for:)) ?? .gray)
            if let average = stats.average {
                Text("Average \(GoalFormat.average(average, goal: stats.goal, estimated: stats.averageIsEstimate)) per day")
                    .font(.caption)
            }
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var parts = ["\(stats.hits) of \(stats.counted) days"]
        if stats.unanswered > 0 { parts.append("\(stats.unanswered) unanswered") }
        if stats.bestStreak > 1 { parts.append("best streak \(stats.bestStreak)") }
        if stats.remaining > 0 { parts.append("\(stats.remaining) left") }
        return parts.joined(separator: " · ")
    }
}

/// The Jan 4 – Feb 11 calorie block: cardio minutes this week vs 120, and average daily
/// deficit vs the 500–750 band. Data arrives via Muse's nightly CalorieDay push; cardio
/// also counts local basketball/cycling/running workouts right away.
struct CalorieBlockCard: View {
    var stats: CalorieBlockStats

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Calorie block", systemImage: "flame").font(.headline)
                Spacer()
                Text("Day \(stats.dayNumber) of \(stats.totalDays)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            row(title: "Cardio this week",
                value: "\(Int(stats.cardioMinutesThisWeek.rounded())) / \(Int(stats.weeklyCardioTarget)) min",
                progress: stats.cardioProgress,
                done: stats.cardioMinutesThisWeek >= stats.weeklyCardioTarget)
            row(title: "Avg deficit",
                value: deficitText,
                progress: stats.deficitProgress,
                done: stats.deficitInBand)
        }
    }

    private var deficitText: String {
        guard let average = stats.averageDeficit else { return "No data yet" }
        let band = "\(Int(stats.deficitBand.lowerBound))–\(Int(stats.deficitBand.upperBound))"
        return "\(Int(average.rounded())) / \(band) cal"
    }

    private func row(title: String, value: String, progress: Double, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.caption.monospacedDigit().bold())
                    .foregroundStyle(done ? .green : .primary)
            }
            ProgressView(value: progress).tint(done ? .green : .blue)
        }
    }
}
