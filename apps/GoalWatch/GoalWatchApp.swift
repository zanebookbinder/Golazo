import GoalKit
import SwiftUI
import UserNotifications
import WatchKit
import WidgetKit

@main
struct GoalWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @State private var path = NavigationPath()
    @State private var page: WatchPage = .today
    @State private var historyOwner: Owner = .me

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                // Swipe between pages: Golazo › Challenge › History › Settings.
                TabView(selection: $page) {
                    TodayView(isVisible: page == .today).tag(WatchPage.today)
                    ChallengeDetailView().tag(WatchPage.challenge)
                    HistoryView(owner: $historyOwner).tag(WatchPage.history)
                    WatchSettingsView().tag(WatchPage.settings)
                }
                .tabViewStyle(.page)
                // The page name sits top-left, on the clock's row, leaving the rest of the screen for content.
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Text(page == .history && !historyOwner.isMe ? "History - Partner" : page.title)
                            .font(.headline)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .navigationDestination(for: WatchRoute.self) { $0.destination }
            }
            .environment(AppModel.shared)
            .onOpenURL(perform: open)
            #if DEBUG
            // For checking screens in the simulator, which can't open URLs on watchOS:
            // SIMCTL_CHILD_GOAL_OPEN_URL=goaltracker://history xcrun simctl launch …
            .task {
                guard let url = WatchAppDelegate.debugOpenURL else { return }
                await AppModel.shared.start()
                open(url)
            }
            #endif
            .onReceive(NotificationCenter.default.publisher(for: .openToday)) { _ in
                path = NavigationPath()
                page = .today
            }
        }
    }
}

extension GoalWatchApp {
    /// goaltracker://today (also the recap, whose questions live on Today), goaltracker://history,
    /// goaltracker://goal?type=steps&day=yesterday
    private func open(_ url: URL) {
        let model = AppModel.shared
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch url.host {
        case "today", "recap":
            path = NavigationPath()
            page = .today
        case "history":
            path = NavigationPath()
            page = .history
        case "goal":
            let day = items.first { $0.name == "day" }?.value == "yesterday" ? model.yesterday : model.today
            if let type = items.first(where: { $0.name == "type" })?.value.flatMap(GoalType.init(rawValue:)),
               let goal = model.data.goals.first(where: { $0.type == type }) {
                path.append(WatchRoute.goalDay(goal, day))
            }
        default:
            break
        }
    }
}

enum WatchPage: Hashable {
    case today, challenge, history, settings

    var title: String {
        switch self {
        case .today: "Golazo"
        case .challenge: "Challenge"
        case .history: "History"
        case .settings: "Settings"
        }
    }
}

enum WatchRoute: Hashable {
    case goalDay(Goal, DayKey)

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .goalDay(let goal, let day): GoalDayView(goal: goal, day: day)
        }
    }
}

extension Notification.Name {
    static let openToday = Notification.Name("openToday")
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The Watch reads Health whenever it's on your wrist (the iPhone can't while locked), so it's the
    /// main uploader of steps and workouts. watchOS allows about four refreshes an hour for an app in
    /// the Smart Stack.
    private let refreshInterval: TimeInterval = 15 * 60

    #if DEBUG
    static let debugOpenURL = ProcessInfo.processInfo.environment["GOAL_OPEN_URL"].flatMap(URL.init(string:))
    #else
    static let debugOpenURL: URL? = nil
    #endif

    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
        RecapScheduler.removeNightly()
        DeviceLink.shared.onAlert = { message in RecapScheduler.postAlert(message) }
        DeviceLink.shared.activate()

        Task { @MainActor in
            let model = AppModel.shared
            model.onChange.append { data in
                WidgetCenter.shared.reloadAllTimelines()
                DeviceLink.shared.push(data, session: nil)
                ProgressReminders.update(data)
                Cheers.announceIfNew(AppModel.shared.celebration, day: AppModel.shared.yesterday)
            }
            await model.start()
            // Screen checks in the simulator skip permission prompts so they don't cover the screen.
            if Self.debugOpenURL == nil {
                try? await HealthCollector.shared.requestAuthorization()
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
            HealthCollector.shared.observe { await AppModel.shared.refresh() }
            await model.refresh()
        }
        scheduleRefresh()
        // The backend's silent push every 30 minutes wakes the app to upload (see wake-devices).
        WKApplication.shared().registerForRemoteNotifications()
    }

    func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
        Task { @MainActor in await AppModel.shared.registerPushToken(deviceToken) }
    }

    func didFailToRegisterForRemoteNotificationsWithError(_ error: Error) {
        print("Remote notifications unavailable: \(error)")
    }

    /// The wake-up push: collect, upload, and pull.
    func didReceiveRemoteNotification(_ userInfo: [AnyHashable: Any]) async -> WKBackgroundFetchResult {
        await AppModel.shared.refresh()
        return .newData
    }

    func applicationDidBecomeActive() {
        Task { @MainActor in await AppModel.shared.refresh() }
    }

    func applicationWillResignActive() {
        AppModel.finishUploads()
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            switch task {
            case let refresh as WKApplicationRefreshBackgroundTask:
                Task { @MainActor in
                    await AppModel.shared.refresh()
                    self.scheduleRefresh()
                    refresh.setTaskCompletedWithSnapshot(false)
                }
            default:
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    private func scheduleRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: .now.addingTimeInterval(refreshInterval), userInfo: nil) { error in
            if let error { print("scheduleBackgroundRefresh: \(error)") }
        }
    }

    // MARK: Notifications

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let day = DayKey(response.notification.date)
        switch response.actionIdentifier {
        case UNNotificationDefaultActionIdentifier where response.notification.request.identifier.hasPrefix("cheer-"):
            await MainActor.run { NotificationCenter.default.post(name: .openToday, object: nil) }
        default:
            break
        }
    }
}
