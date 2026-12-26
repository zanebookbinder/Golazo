import Charts
import GoalKit
import SwiftUI

/// Weight over time: a chart and every entry, each editable.
struct WeightView: View {
    @Environment(AppModel.self) private var model
    @State private var range: Range = .threeMonths
    @State private var editing: DayKey?

    enum Range: String, CaseIterable, Identifiable {
        case month = "30D", threeMonths = "90D", year = "1Y", all = "All"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .month: 30
            case .threeMonths: 90
            case .year: 365
            case .all: nil
            }
        }
    }

    private var unit: Weight.Unit { model.weightUnit }

    private var shown: [(day: DayKey, kilograms: Double)] {
        guard let days = range.days else { return model.weights }
        let cutoff = model.today.adding(days: -days)
        return model.weights.filter { $0.day >= cutoff }
    }

    var body: some View {
        List {
            Section {
                Picker("Range", selection: $range) {
                    ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if shown.count >= 2 {
                    chart.frame(height: 200)
                    if let first = shown.first, let last = shown.last {
                        let change = unit.display(last.kilograms) - unit.display(first.kilograms)
                        LabeledContent("Change", value: String(format: "%+.1f %@", change, unit.rawValue))
                    }
                } else {
                    Text(shown.isEmpty ? "No weights yet." : "Add another day to see a chart.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Entries") {
                ForEach(shown.reversed(), id: \.day) { entry in
                    Button {
                        editing = entry.day
                    } label: {
                        LabeledContent(entry.day.start().formatted(.dateTime.weekday(.abbreviated).month().day()),
                                       value: unit.format(entry.kilograms))
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button("Delete", role: .destructive) { Task { await model.removeWeight(on: entry.day) } }
                    }
                }
            }
        }
        .navigationTitle("Weight")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = model.today } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add weight")
            }
            ToolbarItem(placement: .secondaryAction) {
                Picker("Unit", selection: Binding(get: { unit }, set: { u in Task { await model.setWeightUnit(u) } })) {
                    ForEach(Weight.Unit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
        }
        .sheet(item: $editing) { day in
            WeightEntrySheet(day: day)
        }
    }

    private var chart: some View {
        let values = shown.map { unit.display($0.kilograms) }
        let low = (values.min() ?? 0) - 1, high = (values.max() ?? 0) + 1
        return Chart(shown, id: \.day) { entry in
            LineMark(x: .value("Day", entry.day.start()), y: .value("Weight", unit.display(entry.kilograms)))
                .foregroundStyle(.blue)
            PointMark(x: .value("Day", entry.day.start()), y: .value("Weight", unit.display(entry.kilograms)))
                .foregroundStyle(.blue)
                .symbolSize(20)
        }
        .chartYScale(domain: low...high)
    }
}

/// Enter or change one day's weight. Used from the Weight screen and right after the morning
/// "finalize yesterday" snapshot.
struct WeightEntrySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var day: DayKey
    var isMorningPrompt = false

    @State private var text = ""
    @FocusState private var focused: Bool

    private var unit: Weight.Unit { model.weightUnit }
    private var value: Double? { Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Weight", text: $text)
                            .keyboardType(.decimalPad)
                            .focused($focused)
                            .font(.title2.monospacedDigit())
                        Text(unit.rawValue).foregroundStyle(.secondary)
                    }
                    DatePicker("Day", selection: Binding(get: { day.start() }, set: { day = DayKey($0) }),
                               in: ...Date.now, displayedComponents: .date)
                } footer: {
                    if isMorningPrompt { Text("Optional. You can add or change it later from Today → Weight.") }
                }
                if model.weight(on: day) != nil {
                    Section {
                        Button("Delete this day's weight", role: .destructive) {
                            Task { await model.removeWeight(on: day); dismiss() }
                        }
                    }
                }
            }
            .navigationTitle(isMorningPrompt ? "Morning weight" : "Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isMorningPrompt ? "Skip" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let value else { return }
                        Task {
                            await model.setWeight(kilograms: unit.kilograms(value), on: day)
                            dismiss()
                        }
                    }
                    .disabled(value == nil)
                }
            }
            .onAppear {
                if let existing = model.weight(on: day) { text = String(format: "%.1f", unit.display(existing)) }
                focused = true
            }
            .onChange(of: day) {
                text = model.weight(on: day).map { String(format: "%.1f", unit.display($0)) } ?? ""
            }
        }
        .presentationDetents([.medium])
    }
}
