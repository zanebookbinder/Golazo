import GoalKit
import SwiftUI

/// The last two weeks of weights; tap a day to set or change it.
struct WatchWeightView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            ForEach(0..<14, id: \.self) { offset in
                let day = model.today.adding(days: -offset)
                NavigationLink {
                    WatchWeightEntry(day: day)
                } label: {
                    LabeledContent(label(day), value: model.weight(on: day).map { model.weightUnit.format($0) } ?? "–")
                }
            }
        }
        .navigationTitle("Weight")
    }

    private func label(_ day: DayKey) -> String {
        if day == model.today { return "Today" }
        if day == model.yesterday { return "Yesterday" }
        return day.start().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// Turn the Digital Crown (or tap − / +) to set one day's weight in 0.1 steps.
struct WatchWeightEntry: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: DayKey

    @State private var value = 0.0
    @State private var loaded = false

    private var unit: Weight.Unit { model.weightUnit }
    private var range: ClosedRange<Double> { unit == .lb ? 50...500 : 20...250 }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Button { value = max(range.lowerBound, value - 0.1) } label: { Image(systemName: "minus") }
                    .frame(width: 40)
                VStack(spacing: 0) {
                    Text(String(format: "%.1f", value))
                        .font(.title2.monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(unit.rawValue).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .focusable()
                .digitalCrownRotation($value, from: range.lowerBound, through: range.upperBound, by: 0.1,
                                      sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                Button { value = min(range.upperBound, value + 0.1) } label: { Image(systemName: "plus") }
                    .frame(width: 40)
            }
            .buttonStyle(.bordered)
            Button("Save") {
                Task {
                    await model.setWeight(kilograms: unit.kilograms((value * 10).rounded() / 10), on: day)
                    dismiss()
                }
            }
            .buttonStyle(.borderedProminent)
            if model.weight(on: day) != nil {
                Button("Delete", role: .destructive) {
                    Task { await model.removeWeight(on: day); dismiss() }
                }
                .font(.footnote)
            }
        }
        .navigationTitle(day == model.today ? "Today" : day.start().formatted(.dateTime.month(.abbreviated).day()))
        .onAppear {
            guard !loaded else { return }
            loaded = true
            // Start from this day's weight, else the most recent one, else a typical weight.
            let kg = model.weight(on: day) ?? model.weights.last?.kilograms ?? 70
            value = (unit.display(kg) * 10).rounded() / 10
        }
    }
}
