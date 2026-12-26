import Foundation
import UserNotifications

/// Watch-only alerts. The nightly recap notification is gone (questions are asked the morning after,
/// from the iPhone), so this only clears it from older installs.
enum RecapScheduler {
    static func removeNightly() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["nightly-recap"])
    }

    /// Immediate alert, e.g. "Screen Time access was lost" from the iPhone.
    static func postAlert(_ message: String) {
        let content = UNMutableNotificationContent()
        content.title = "Golazo"
        content.body = message
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
