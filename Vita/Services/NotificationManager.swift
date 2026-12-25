import Foundation
import UserNotifications

/// Vita sends two kinds of notification, both set in You → Notifications: a reminder to log data
/// (on by default: food, every day at 22:00) and an optional daily check-in (off by default).
struct CheckInInput {
    var enabled: Bool
    /// Minutes after midnight.
    var minutes: Int
    /// Today's summary, e.g. "5.4 km walked · Gym 30 min · slept 7h 30m".
    var todaySummary: String
    var reminder: UploadReminder
    var now: Date = .now
}

enum NotificationManager {
    private static let idPrefix = "checkin-"

    private static let uploadPrefix = "upload-"
    /// Key in a notification's `userInfo` naming what to log when it's tapped.
    static let logKey = "log"

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Plans the check-in for today (with today's numbers) and the next 6 days. Runs on launch,
    /// in the background and after every log, so today's text stays current.
    static func reschedule(_ i: CheckInInput) async {
        let center = UNUserNotificationCenter.current()
        // Also clears reminders scheduled by older versions (meals, steps, workouts, wind-down).
        center.removeAllPendingNotificationRequests()
        await scheduleUploadReminder(i.reminder, on: center)
        guard i.enabled else { return }

        let cal = Calendar.current
        let today = cal.startOfDay(for: i.now)
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let fire = cal.date(bySettingHour: i.minutes / 60, minute: i.minutes % 60, second: 0, of: day),
                  fire > i.now else { continue }
            let content = UNMutableNotificationContent()
            content.title = "How did today go?"
            content.body = offset == 0
                ? "\(i.todaySummary). Tap to adjust anything."
                : "A quick look at sleep, activity and food. Tap to adjust anything."
            content.sound = .default
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            try? await center.add(UNNotificationRequest(identifier: "\(idPrefix)\(offset)", content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    /// Repeating triggers, so the reminder keeps coming even if the app isn't opened.
    private static func scheduleUploadReminder(_ reminder: UploadReminder, on center: UNUserNotificationCenter) async {
        guard reminder.enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.userInfo = [logKey: reminder.kind.rawValue]
        for (i, comps) in reminder.fireComponents.enumerated() {
            try? await center.add(UNNotificationRequest(identifier: "\(uploadPrefix)\(i)", content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
        }
    }
}
