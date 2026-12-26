import GoalKit
import SwiftUI
import UIKit
import UserNotifications

/// Runs the Snapshot shortcut from inside the app. The app can't screenshot Apple's report view
/// itself, so it asks Shortcuts to run the shortcut via x-callback-url; Shortcuts opens the Snapshot
/// screen, screenshots it, submits the numbers, then returns to `goaltracker://snapshot-done`.
enum SnapshotRunner {
    static func shortcutName(for day: SnapshotDay) -> String {
        day == .today ? "Snapshot" : "Snapshot (Yesterday)"
    }

    static func runURL(for day: SnapshotDay) -> URL {
        var components = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        components.queryItems = [
            .init(name: "name", value: shortcutName(for: day)),
            .init(name: "x-success", value: "goaltracker://snapshot-done"),
            .init(name: "x-error", value: "goaltracker://snapshot-failed"),
            .init(name: "x-cancel", value: "goaltracker://snapshot-failed?errorMessage=Cancelled"),
        ]
        return components.url!
    }

    @MainActor static func run(_ day: SnapshotDay) {
        UIApplication.shared.open(runURL(for: day)) { opened in
            EventLog.append(opened ? .info : .error, opened ? "Started the \(shortcutName(for: day)) shortcut" : "Couldn't open Shortcuts")
            ScreenTimeMonitor.writeDebugLog()
        }
    }

    /// The Snapshot screen currently up, if any (read after delays, where SwiftUI state can't be trusted).
    @MainActor static var showing: SnapshotDay?

    /// When the shortcut last reported back, to ignore its "show the screen" link if it arrives late.
    @MainActor static var finishedAt: Date?

    /// A snapshot asked for from a notification, a button, or a link. The app shows the Snapshot
    /// screen first (once it's active, so the report draws), waits for the numbers to appear, and only
    /// then starts the shortcut, which comes back to a screen that's already drawn. Kept here until
    /// the app's scene picks it up, since a notification tap can arrive before the scene is ready.
    @MainActor private(set) static var requested: SnapshotDay?

    @MainActor static func request(_ day: SnapshotDay) {
        requested = day
        NotificationCenter.default.post(name: .snapshotRequested, object: nil)
    }

    @MainActor static func takeRequest() -> SnapshotDay? {
        defer { requested = nil }
        return requested
    }

    /// The signed shortcut files bundled with the app, for one-tap install.
    static func bundledShortcut(for day: SnapshotDay) -> URL? {
        Bundle.main.url(forResource: shortcutName(for: day), withExtension: "shortcut")
    }

    /// The most recent snapshot outcome in the last few minutes, to show when Shortcuts returns.
    static func latestOutcome() -> SnapshotOutcome? {
        guard let event = EventLog.read().last(where: { $0.kind == .snapshot || $0.kind == .snapshotRejected }),
              event.date.timeIntervalSinceNow > -5 * 60 else { return nil }
        return SnapshotOutcome(succeeded: event.kind == .snapshot, message: event.message)
    }
}

struct SnapshotOutcome: Identifiable {
    let id = UUID()
    var succeeded: Bool
    var message: String
}

/// goaltracker:// links the app handles for snapshots.
enum SnapshotLink {
    /// Show the Snapshot screen (the shortcut's first step).
    case show(SnapshotDay)
    /// Run the shortcut (from a notification or widget).
    case run(SnapshotDay)
    /// Shortcuts finished the shortcut.
    case finished
    case failed(String)

    init?(url: URL) {
        guard url.scheme == "goaltracker" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let day: SnapshotDay = items.first { $0.name == "day" }?.value == "yesterday" ? .yesterday : .today
        switch url.host {
        case "snapshot": self = .show(day)
        case "take-snapshot": self = .run(day)
        case "snapshot-done": self = .finished
        case "snapshot-failed": self = .failed(items.first { $0.name == "errorMessage" }?.value ?? "The shortcut didn't finish.")
        default: return nil
        }
    }
}

/// Evening and morning notifications that run the snapshot when tapped.
enum SnapshotReminders {
    struct Settings: Codable, Equatable {
        var eveningOn = true
        /// Minutes after midnight. Default 9pm, before the 9:30 recap so it has exact numbers.
        var eveningMinutes = 21 * 60
        /// Morning "finalize yesterday" reminder, repeated hourly during a challenge (see MorningFinalizeReminders).
        var morningOn = true
        /// No longer used (morning reminders follow your wake time); kept so saved settings still decode.
        var morningMinutes = 8 * 60
    }

    static let dayKey = "snapshotDay"
    private static let settingsKey = "snapshotReminders"
    private static let ids = ["snapshot-evening", "snapshot-morning"] // "snapshot-morning" is retired

    static var settings: Settings {
        get {
            AppGroup.defaults.data(forKey: settingsKey).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        }
        set {
            AppGroup.defaults.set(try? JSONEncoder().encode(newValue), forKey: settingsKey)
        }
    }

    static func schedule() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        let settings = settings
        guard settings.eveningOn || settings.morningOn else { return }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }

        func add(_ id: String, minutes: Int, title: String, body: String, day: SnapshotDay) async {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.userInfo = [dayKey: day.rawValue]
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60), repeats: true)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
        if settings.eveningOn {
            await add(ids[0], minutes: settings.eveningMinutes, title: "Record today's screen time",
                      body: "Tap to take a snapshot of your exact screen time and pickups.", day: .today)
        }
    }
}

/// Morning "finalize yesterday" reminder: one as soon as the phone has this morning's sleep data
/// (i.e. you're up), and when yesterday was a challenge day, hourly after that until yesterday is
/// finalized: the snapshot taken (when screen time or pickups applied) and yesterday's questions
/// (over-eating, and anything that couldn't be measured) answered. Nothing more once it's done.
///
/// Local notifications can't check conditions when they fire, so this is re-planned whenever data
/// changes: the current hour's reminder is posted now if it hasn't been, later ones are scheduled,
/// and everything is cancelled once yesterday is finalized.
enum MorningFinalizeReminders {
    private static let prefix = "finalize-yesterday-"
    private static let maxReminders = 12
    /// If no sleep data has arrived by then, start anyway.
    private static let fallbackHour = 9
    private static let lastHour = 21
    private static let postedKey = "finalizePosted"
    static let category = "YESTERDAY"
    static let didNotOvereat = "OVEREAT_NO"
    static let overate = "OVEREAT_YES"
    static let answerDayKey = "answerDay"

    static func registerCategory() {
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(
            identifier: category,
            actions: [
                UNNotificationAction(identifier: didNotOvereat, title: "Didn't over-eat"),
                UNNotificationAction(identifier: overate, title: "Did over-eat"),
            ],
            intentIdentifiers: []
        )])
    }

    @MainActor static func update(_ data: StoreData, now: Date = .now) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<maxReminders).map { prefix + String($0) })

        let calendar = Calendar.current
        let today = DayKey(now), yesterday = today.adding(days: -1)
        let needsSnapshot = MorningFinalize.isNeeded(goals: data.activeGoals, yesterday: yesterday)
            && !MorningFinalize.isDone(metrics: data.metrics.values, goals: data.activeGoals, yesterday: yesterday)
        let questions = GoalEvaluator.questions(for: data.summaries(for: yesterday))
        guard SnapshotReminders.settings.morningOn, needsSnapshot || !questions.isEmpty else { return }
        let content = content(snapshot: needsSnapshot, questions: questions, yesterday: yesterday)

        // You're up: this morning's final wake time from sleep data, or the fallback hour.
        let wake = data.metrics.values
            .first { $0.type == .wakeup && $0.date == today && $0.source == .healthKit }?.recordedAt
            ?? calendar.date(byAdding: .hour, value: fallbackHour, to: today.start())!
        let stop = calendar.date(byAdding: .hour, value: lastHour, to: today.start())!
        // Every morning once; when yesterday was a challenge day, again every hour until it's done.
        let inChallenge = data.activeChallenge.map { $0.start <= yesterday && yesterday <= $0.end } ?? false
        let slots = (0..<(inChallenge ? maxReminders : 1)).map { wake.addingTimeInterval(Double($0) * 3600) }.filter { $0 < stop }

        // The latest slot that's already due is posted now, once.
        if let due = slots.lastIndex(where: { $0 <= now }) {
            let posted = UserDefaults.standard.string(forKey: postedKey) ?? ""
            let key = "\(today.rawValue)#\(due)"
            if posted != key {
                UserDefaults.standard.set(key, forKey: postedKey)
                center.add(UNNotificationRequest(identifier: prefix + "now", content: content, trigger: nil))
            }
        }
        for (index, slot) in slots.enumerated() where slot > now {
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: slot)
            center.add(UNNotificationRequest(identifier: prefix + String(index), content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
        }
    }

    /// The real alert, 5 seconds from now (leave the app or lock the phone to see it), for testing.
    @MainActor static func sendTest(_ data: StoreData) {
        let yesterday = DayKey.today().adding(days: -1)
        let questions = GoalEvaluator.questions(for: data.summaries(for: yesterday))
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: prefix + "test",
            content: content(snapshot: true, questions: questions, yesterday: yesterday),
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
    }

    private static func content(snapshot: Bool, questions: [GoalType], yesterday: DayKey) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Finalize yesterday"
        let ask = questions.contains(.overeating) ? "Did you over-eat yesterday?" : (questions.isEmpty ? "" : "Answer yesterday's questions in Golazo.")
        content.body = snapshot
            ? "Tap to record yesterday's final screen time and pickups." + (ask.isEmpty ? "" : " " + ask)
            : ask
        // Silent: it repeats hourly on challenge days.
        var info: [String: String] = [answerDayKey: yesterday.rawValue]
        // Tapping runs the Yesterday snapshot when it's still needed; otherwise it just opens the app.
        if snapshot { info[SnapshotReminders.dayKey] = SnapshotDay.yesterday.rawValue }
        content.userInfo = info
        if questions.contains(.overeating) { content.categoryIdentifier = category }
        return content
    }
}

/// Tapping a snapshot reminder runs the shortcut.
final class PhoneAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        MorningFinalizeReminders.registerCategory()
        // New sleep data wakes the app (HealthKit background delivery), so the morning reminder can
        // go out as soon as you're up.
        HealthCollector.shared.observe { await AppModel.shared.refresh() }
        // The backend's silent push every 30 minutes wakes the app to upload (see wake-devices).
        application.registerForRemoteNotifications()
        // Health data can't be read while the phone is locked, so catch up (and upload) at unlock
        // whenever the app is still around in the background.
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                                               object: nil, queue: .main) { _ in
            Task { await AppModel.shared.refresh() }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { await AppModel.shared.registerPushToken(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Remote notifications unavailable: \(error)")
    }

    /// The wake-up push: collect, upload, and pull.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await AppModel.shared.refresh()
        await ScreenTimeMonitor.checkHealth()
        return .newData
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == MorningFinalizeReminders.didNotOvereat || response.actionIdentifier == MorningFinalizeReminders.overate,
           let raw = info[MorningFinalizeReminders.answerDayKey] as? String, let day = DayKey(rawValue: raw) {
            await AppModel.shared.answer(.overeating, yes: response.actionIdentifier == MorningFinalizeReminders.overate, day: day)
            return
        }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let raw = response.notification.request.content.userInfo[SnapshotReminders.dayKey] as? String,
              let day = SnapshotDay(rawValue: raw) else { return }
        await MainActor.run { SnapshotRunner.request(day) }
    }
}

/// Take-snapshot buttons, shown on the Today screen.
struct SnapshotButtons: View {
    var body: some View {
        Section {
            Button {
                SnapshotRunner.request(.today)
            } label: {
                Label("Take snapshot now", systemImage: "camera.viewfinder")
            }
            Button {
                SnapshotRunner.request(.yesterday)
            } label: {
                Label("Finalize yesterday", systemImage: "sunrise")
            }
        } header: {
            Text("Exact screen time")
        } footer: {
            Text("Runs the Snapshot shortcut: Shortcuts opens for a few seconds, then brings you back here.")
        }
    }
}

/// One-tap install of the bundled shortcuts through the share sheet (choose Shortcuts).
struct ShortcutInstallButtons: View {
    var body: some View {
        ForEach([SnapshotDay.today, .yesterday]) { day in
            if let url = SnapshotRunner.bundledShortcut(for: day) {
                ShareLink(item: url) {
                    Label("Install \"\(SnapshotRunner.shortcutName(for: day))\" shortcut", systemImage: "square.and.arrow.down")
                }
            }
        }
    }
}

/// Reminder toggles and times, shown in Settings.
struct SnapshotReminderSettings: View {
    @State private var settings = SnapshotReminders.settings
    @State private var testSent = false

    var body: some View {
        Toggle("Evening reminder", isOn: $settings.eveningOn)
            .onChange(of: settings) {
                SnapshotReminders.settings = settings
                Task { await SnapshotReminders.schedule() }
            }
        if settings.eveningOn {
            DatePicker("Time", selection: time(\.eveningMinutes), displayedComponents: .hourAndMinute)
        }
        Toggle("Finalize yesterday & over-eating (after waking; hourly during a challenge)", isOn: $settings.morningOn)
        Button("Test the Finalize yesterday alert") {
            MorningFinalizeReminders.sendTest(AppModel.shared.data)
            testSent = true
        }
        if testSent {
            Text("Sending in 5 seconds. Go to the Home Screen or lock your phone, then tap it.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func time(_ keyPath: WritableKeyPath<SnapshotReminders.Settings, Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(byAdding: .minute, value: settings[keyPath: keyPath], to: Calendar.current.startOfDay(for: .now))! },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings[keyPath: keyPath] = c.hour! * 60 + c.minute!
            }
        )
    }
}
