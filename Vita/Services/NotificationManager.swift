import Foundation
import UserNotifications

enum NotificationManager {
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Re-plans the next 7 days of nudges. Called whenever the app becomes active
    /// or the profile changes, so content always reflects the latest plan.
    static func reschedule(profile p: UserProfile, plan: Plan, focusSleep: Bool, enabled: Bool) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard enabled else { return }

        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let dayIndex = cal.ordinality(of: .day, in: .year, for: day) ?? offset

            for (type, minutes, lead) in [(MealType.breakfast, p.breakfastMinutes, 15), (.lunch, p.lunchMinutes, 30), (.dinner, p.dinnerMinutes, 30)] {
                let kcal = Coach.targetCalories(for: type, plan: plan)
                let idea = Coach.idea(for: type, goal: p.goal, focusSleep: focusSleep, day: dayIndex)
                add(center, id: "\(type.rawValue)-\(offset)", day: day, minutes: minutes - lead,
                    title: "\(type.title) in \(lead) min",
                    body: "Aim for ~\(kcal) kcal. Idea: \(idea).")
            }

            let bed = Coach.bedtime(for: p, plan: plan)
            add(center, id: "winddown-\(offset)", day: day, minutes: bed - 45,
                title: focusSleep ? "Busy week — sleep comes first" : "Time to wind down",
                body: "Bed at \(bed.clockString) gets you \(Coach.formatHours(plan.sleepHours)). Dim the lights and put the phone away.")

            if !focusSleep {
                add(center, id: "move-\(offset)", day: day, minutes: 17 * 60 + 30,
                    title: "How are your steps?",
                    body: "Your goal is \(plan.steps.formatted()) steps. A short walk now makes it easy.")
            }
        }
    }

    private static func add(_ center: UNUserNotificationCenter, id: String, day: Date, minutes: Int,
                            title: String, body: String) {
        let m = (minutes + 24 * 60) % (24 * 60)
        guard let fire = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day),
              fire > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
