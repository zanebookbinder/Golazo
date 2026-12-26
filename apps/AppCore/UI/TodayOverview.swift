import GoalKit
import SwiftUI

/// A goal to open from the Golazo page: yours (editable) or your partner's (read-only).
struct GoalOpen: Hashable {
    var goal: Goal
    var owner: Owner
}

/// The Golazo page's two columns: you on the left, your partner on the right. A header row with each
/// person's completion count, then one section per goal with each person's ring and progress. Tap a
/// ring to open that person's goal page.
struct SideBySideToday: View {
    @Environment(AppModel.self) private var model
    @Binding var open: GoalOpen?

    #if os(watchOS)
    private let ringSize: CGFloat = 30
    private let lineWidth: CGFloat = 3
    #else
    private let ringSize: CGFloat = 44
    private let lineWidth: CGFloat = 4
    #endif

    private var partnerOwner: Owner? { model.partner.map { .partner($0.ownerId) } }

    var body: some View {
        Section {
            HStack(alignment: .top) {
                header(name: model.myName, owner: .me)
                if let partner = model.partner, let owner = partnerOwner {
                    header(name: partner.name, owner: owner)
                } else {
                    VStack {
                        Text("No partner").font(.headline).foregroundStyle(.secondary)
                        Text(model.isSignedIn ? "Add one in Settings" : "Sign in to add one")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }

        ForEach(goalTypes, id: \.self) { type in
            Section {
                HStack(alignment: .top) {
                    cell(type, owner: .me)
                    if let owner = partnerOwner {
                        cell(type, owner: owner)
                    } else {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            } header: {
                Label(type.title, systemImage: type.symbol)
            }
        }
    }

    /// Goals either of you has on, in the usual order.
    private var goalTypes: [GoalType] {
        let on = Set(Owner.me.goals(model).map(\.type)).union(partnerOwner.map { $0.goals(model).map(\.type) } ?? [])
        return GoalType.allCases.filter(on.contains)
    }

    private func header(name: String, owner: Owner) -> some View {
        let statuses = owner.goals(model).map { owner.summary(model, $0, model.today)?.status }
        let applicable = statuses.filter { $0 != .off }.count
        let hits = statuses.filter { $0 == .hit }.count
        return VStack(spacing: 2) {
            Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Text("\(hits) of \(applicable) completed")
                .font(.caption2).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(freshness(owner, now: context.date))
                    .font(.caption2).foregroundStyle(.tertiary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Yours: when this device last synced. Your partner's: when their numbers last changed in AWS.
    private func freshness(_ owner: Owner, now: Date) -> String {
        let date: Date? = switch owner {
        case .me: model.lastSyncedAt
        case .partner: owner.summaries(model).filter { $0.date == model.today }.map(\.updatedAt).max()
        }
        if owner.isMe, model.lastSyncError != nil {
            return date.map { "Sync failed · \(ago($0, now: now))" } ?? "Sync failed"
        }
        guard let date else { return owner.isMe ? "Not synced yet" : "No data yet today" }
        return ago(date, now: now)
    }

    private func ago(_ date: Date, now: Date) -> String {
        // "1m ago", "45m ago", "1hr ago", "2hrs ago", "3d ago"
        let minutes = max(1, Int(now.timeIntervalSince(date) / 60))
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        if hours < 24 { return hours == 1 ? "1hr ago" : "\(hours)hrs ago" }
        return "\(hours / 24)d ago"
    }

    @ViewBuilder
    private func cell(_ type: GoalType, owner: Owner) -> some View {
        if let goal = owner.goals(model).first(where: { $0.type == type }) {
            let summary = owner.summary(model, goal, model.today)
            Button {
                open = GoalOpen(goal: goal, owner: owner)
            } label: {
                VStack(spacing: 4) {
                    GoalRing(goal: goal, summary: summary, size: ringSize, lineWidth: lineWidth)
                    Text(GoalFormat.value(summary, goal: goal))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            #if os(watchOS)
            .buttonStyle(.plain)
            #else
            .buttonStyle(.borderless)
            .foregroundStyle(.primary)
            #endif
        } else {
            // They don't have this goal on.
            Text("–").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: ringSize)
        }
    }
}

extension View {
    /// Opens a goal tapped on the Golazo page.
    func goalOpenDestination(_ open: Binding<GoalOpen?>, day: DayKey) -> some View {
        navigationDestination(item: open) { target in
            GoalDayView(goal: target.goal, day: day, owner: target.owner)
        }
    }
}

/// Last successful sync, the last error if the latest attempt failed, and a button to retry.
struct SyncStatusRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LabeledContent("Last synced", value: model.lastSyncedAt?.formatted(date: .omitted, time: .shortened) ?? "Never")
        LabeledContent("Signed in", value: model.isSignedIn ? "Yes" : "No")
        if let error = model.lastSyncError {
            Text(error).font(.footnote).foregroundStyle(.red)
        }
        Button("Sync now") { Task { await model.refresh() } }
            .disabled(model.isRefreshing)
    }
}
