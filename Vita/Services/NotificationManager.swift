import Foundation
import UserNotifications

/// Vita sends at most one notification a day: an optional check-in at a time the user picks.
/// Off by default. Everything else (sleep, walking, workouts) is assumed or read from Health,
/// and adjusted from the widgets.
struct CheckInInput {
    var enabled: Bool
    /// Minutes after midnight.
    var minutes: Int
    /// Today's summary, e.g. "5.4 km walked · Gym 30 min · slept 7h 30m".
    var todaySummary: String
    var now: Date = .now
}

enum NotificationManager {
    private static let idPrefix = "checkin-"

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Plans the check-in for today (with today's numbers) and the next 6 days. Runs on launch,
    /// in the background and after every log, so today's text stays current.
    static func reschedule(_ i: CheckInInput) async {
        let center = UNUserNotificationCenter.current()
        // Also clears reminders scheduled by older versions (meals, steps, workouts, wind-down).
        center.removeAllPendingNotificationRequests()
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
}
