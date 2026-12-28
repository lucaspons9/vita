import Foundation
import UserNotifications

/// Local notifications for the reminders in You → Notifications (`ReminderPlanner` decides which and when).
enum NotificationManager {
    /// Key in a notification's `userInfo` naming its reminder type, read when it's tapped.
    static let typeKey = "type"

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    /// Replaces everything pending. Runs on launch, in the background and after every log.
    static func schedule(_ planned: [PlannedNotification]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for (i, n) in planned.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = n.title
            content.body = n.body
            content.sound = .default
            content.userInfo = [typeKey: n.type.rawValue]
            try? await center.add(UNNotificationRequest(identifier: "\(n.type.rawValue)-\(i)", content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: n.components, repeats: n.repeats)))
        }
    }
}
