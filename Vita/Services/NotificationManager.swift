import Foundation
import UserNotifications

/// Everything the planner needs to decide which reminders still make sense.
struct NudgeInput {
    /// Meal times already adjusted to when the user actually eats.
    var profile: UserProfile
    var plan: Plan
    var focusSleep: Bool
    var enabled: Bool
    var caloriesToday: Int
    /// Meals logged or skipped today.
    var doneMealsToday: Set<MealType>
    var stepsToday: Int
    var hasStepData: Bool
    var lastNightSleep: Double
    var daysWithoutWorkout: Int = 0
    var now: Date = .now
}

enum NotificationManager {
    enum Category {
        static let meal = "MEAL"
        static let move = "MOVE"
        static let sleep = "SLEEP"
        static let workout = "WORKOUT"
    }

    enum Action {
        static let logVoice = "LOG_VOICE"
        static let skipMeal = "SKIP_MEAL"
        static let snoozeHour = "SNOOZE_1H"
        static let snooze15 = "SNOOZE_15"
        static let logWorkout = "LOG_WORKOUT"
    }

    /// Snoozed and test reminders survive re-planning.
    private static let keepPrefix = "keep-"

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func registerCategories() {
        let log = UNNotificationAction(identifier: Action.logVoice, title: "Log by voice", options: [.foreground],
                                       icon: UNNotificationActionIcon(systemImageName: "mic.fill"))
        let skip = UNNotificationAction(identifier: Action.skipMeal, title: "Skip this meal", options: [],
                                        icon: UNNotificationActionIcon(systemImageName: "xmark"))
        let hour = UNNotificationAction(identifier: Action.snoozeHour, title: "Remind me in 1 hour", options: [],
                                        icon: UNNotificationActionIcon(systemImageName: "clock"))
        let quarter = UNNotificationAction(identifier: Action.snooze15, title: "Remind me in 15 min", options: [],
                                           icon: UNNotificationActionIcon(systemImageName: "clock"))
        let workout = UNNotificationAction(identifier: Action.logWorkout, title: "Log workout", options: [.foreground],
                                           icon: UNNotificationActionIcon(systemImageName: "plus"))
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Category.workout, actions: [workout, hour], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.meal, actions: [log, skip], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.move, actions: [hour], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.sleep, actions: [quarter], intentIdentifiers: []),
        ])
    }

    /// Re-plans the next 7 days from the latest data. Runs on launch, in the background
    /// (Health updates, app refresh) and whenever a meal is logged, so today's reminders
    /// never nag about something already done.
    static func reschedule(_ i: NudgeInput) async {
        let center = UNUserNotificationCenter.current()
        // Re-planned reminders are rebuilt below; snoozed ones are kept unless their meal is already done.
        let stale = await center.pendingNotificationRequests().filter { r in
            guard r.identifier.hasPrefix(keepPrefix) else { return true }
            let meal = (r.content.userInfo["meal"] as? String).flatMap(MealType.init(rawValue:))
            return meal.map(i.doneMealsToday.contains) ?? false
        }
        center.removePendingNotificationRequests(withIdentifiers: stale.map(\.identifier))
        guard i.enabled else { return }

        let cal = Calendar.current
        let today = cal.startOfDay(for: i.now)
        let p = i.profile
        let bed = Coach.bedtime(for: p, plan: i.plan)
        let meals: [(MealType, Int, Int)] = [(.breakfast, p.breakfastMinutes, 15), (.lunch, p.lunchMinutes, 30), (.dinner, p.dinnerMinutes, 30)]

        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let dayIndex = cal.ordinality(of: .day, in: .year, for: day) ?? offset
            let isToday = offset == 0
            let remaining = i.plan.calories - (isToday ? i.caloriesToday : 0)

            for (type, minutes, lead) in meals {
                if isToday && i.doneMealsToday.contains(type) { continue }
                let target = min(Coach.targetCalories(for: type, plan: i.plan), max(remaining, 200))
                let idea = Coach.idea(for: type, goal: p.goal, focusSleep: i.focusSleep, day: dayIndex)
                add(center, id: "\(type.rawValue)-\(offset)", day: day, minutes: minutes - lead,
                    title: "\(type.title) in \(lead) min",
                    body: "Aim for ~\(target) kcal. Idea: \(idea).",
                    category: Category.meal, userInfo: ["meal": type.rawValue])
            }

            let shortNight = isToday && i.lastNightSleep > 0 && i.lastNightSleep < i.plan.sleepHours - 0.5
            let title: String
            let body: String
            if shortNight {
                title = "Catch up on sleep tonight"
                body = "You slept \(Coach.formatHours(i.lastNightSleep)) last night. Lights off by \(bed.clockString) and you'll feel it tomorrow."
            } else if i.focusSleep {
                title = "Busy week — sleep comes first"
                body = "Bed at \(bed.clockString) gets you \(Coach.formatHours(i.plan.sleepHours)). Screens off now."
            } else {
                title = "Time to wind down"
                body = "Bed at \(bed.clockString) gets you \(Coach.formatHours(i.plan.sleepHours)). Dim the lights and put the phone away."
            }
            add(center, id: "winddown-\(offset)", day: day, minutes: bed - (shortNight ? 60 : 45),
                title: title, body: body, category: Category.sleep)
        }

        // Steps: only today, only when actually behind. Re-checked on every background refresh.
        if !i.focusSleep, i.hasStepData,
           let gap = Coach.stepGap(steps: i.stepsToday, plan: i.plan, profile: p, now: i.now), gap >= 1500 {
            let now = i.now.minutesSinceMidnight
            let bedLimit = (p.bedMinutes < p.wakeMinutes ? p.bedMinutes + 24 * 60 : p.bedMinutes) - 90
            if let slot = [11 * 60 + 30, 15 * 60, 18 * 60].first(where: { $0 >= now + 5 && $0 < bedLimit }) {
                let walk = max(10, Int((Double(gap) / 500).rounded(.up)) * 5)
                add(center, id: "move-today", day: today, minutes: slot,
                    title: "\(gap.formatted()) steps behind",
                    body: "A \(walk) min walk gets you back on track.",
                    category: Category.move)
            }
        }

        scheduleWorkoutNudges(i, center: center, today: today)
    }

    private static func scheduleWorkoutNudges(_ i: NudgeInput, center: UNUserNotificationCenter, today: Date) {
        // "No workout in 3 days": today and the next days it would still apply. Logging a workout re-plans and clears them.
        let slot = Coach.workoutSlot(i.profile)
        let minutes = i.focusSleep ? 15 : 20
        for offset in 0..<4 {
            let days = i.daysWithoutWorkout + offset
            guard days >= Coach.workoutGapDays,
                  let day = Calendar.current.date(byAdding: .day, value: offset, to: today) else { continue }
            if offset == 0 && slot <= i.now.minutesSinceMidnight + 5 { continue }
            add(center, id: "workout-\(offset)", day: day, minutes: slot,
                title: "No workout in \(days) days",
                body: i.focusSleep
                    ? "A \(minutes) min walk clears your head and helps you sleep tonight."
                    : "A \(minutes) min walk before dinner fits now. Did something else? Log it.",
                category: Category.workout)
        }
    }

    static func snooze(_ content: UNNotificationContent, minutes: Int) {
        guard let copy = content.mutableCopy() as? UNMutableNotificationContent else { return }
        // Calendar trigger so "Upcoming reminders" shows the real fire time (interval triggers report now + interval).
        let fire = Date.now.addingTimeInterval(TimeInterval(minutes * 60))
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(keepPrefix)\(UUID().uuidString)",
                                                                     content: copy, trigger: trigger))
    }

    struct Upcoming: Identifiable {
        let id: String
        let date: Date
        let title: String
        let body: String
    }

    static func upcoming() async -> [Upcoming] {
        await UNUserNotificationCenter.current().pendingNotificationRequests().compactMap { r -> Upcoming? in
            let date = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
                ?? (r.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
            return date.map { Upcoming(id: r.identifier, date: $0, title: r.content.title, body: r.content.body) }
        }
        .sorted { $0.date < $1.date }
    }

    /// Launch with `-nudgeTest` to get a meal and a steps reminder within seconds (for checking the action buttons).
    static func sendTest() async {
        guard await requestAuthorization() else { return }
        let center = UNUserNotificationCenter.current()
        let tests: [(Double, String, String, String, [String: String])] = [
            (5.0, "Lunch in 30 min", "Aim for ~650 kcal. Idea: Chicken, rice and vegetables.", Category.meal, ["meal": MealType.lunch.rawValue]),
            (12.0, "2,400 steps behind", "A 25 min walk gets you back on track.", Category.move, [:]),
        ]
        for (delay, title, body, category, info) in tests {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.categoryIdentifier = category
            content.userInfo = info
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "\(keepPrefix)test-\(category)", content: content, trigger: trigger))
        }
    }

    private static func add(_ center: UNUserNotificationCenter, id: String, day: Date, minutes: Int,
                            title: String, body: String, category: String, userInfo: [String: String] = [:]) {
        let m = (minutes + 24 * 60) % (24 * 60)
        guard let fire = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day),
              fire > .now else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = userInfo
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
