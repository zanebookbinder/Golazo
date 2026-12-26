import GoalKit
import SwiftUI

/// The Golazo page: you and your partner side by side, one section per goal. The recap questions sit at the top when they're due. Tap a goal for its page.
/// watchOS doesn't allow WebSocket subscriptions outside audio apps, so your partner's goals are
/// polled every minute while this page is on screen.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    /// Pages stay loaded when swiped away, so polling is tied to being the current page.
    var isVisible: Bool
    @State private var open: GoalOpen?

    var body: some View {
        List {
            if let celebration = model.celebration {
                CelebrationBanner(celebration: celebration)
            }
            ForEach(model.questionDays, id: \.self) { day in
                QuestionsCard(day: day)
            }

            SideBySideToday(open: $open)

            if let block = model.calorieBlockStats() {
                CalorieBlockCard(stats: block)
            }

            if model.tracksWeight {
                Section {
                    NavigationLink {
                        WatchWeightView()
                    } label: {
                        LabeledContent {
                            Text(model.weight(on: model.today).map { model.weightUnit.format($0) } ?? "Add")
                        } label: {
                            Label("Weight", systemImage: "scalemass")
                        }
                    }
                }
            }

            Section {} footer: {
                Text("Swipe for Challenge, History, and Settings.")
            }
        }
        .goalOpenDestination($open, day: model.today)
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .task(id: isVisible) {
            while isVisible, model.isSignedIn, !Task.isCancelled {
                await model.refreshPartners()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}
