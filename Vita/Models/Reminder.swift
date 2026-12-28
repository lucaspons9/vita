import Foundation

enum ReminderType: String, Codable, CaseIterable {
    case logFood, logSleep, logWorkout, logWeight, checkIn, weeklyRecap, windDown, noWorkout

    static let logs: [ReminderType] = [.logFood, .logSleep, .logWorkout, .logWeight]
    var isLog: Bool { Self.logs.contains(self) }

    var title: String {
        switch self {
        case .logFood: "Log your food"
        case .logSleep: "Log your sleep"
        case .logWorkout: "Log your workout"
        case .logWeight: "Log your weight"
        case .checkIn: "Daily check-in"
        case .weeklyRecap: "Weekly recap"
        case .windDown: "Wind down"
        case .noWorkout: "No workout in 3 days"
        }
    }
}

/// One notification the user set up in You → Notifications.
struct Reminder: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: ReminderType
    var enabled = true
    /// Minutes after midnight. Unused by wind down, which follows bedtime.
    var minutes: Int
    /// `Calendar` weekdays (1 = Sunday … 7 = Saturday).
    var weekdays: Set<Int> = Set(1...7)
    /// Log reminders: stay quiet once it's logged.
    var onlyIfMissing = true

    static func make(_ type: ReminderType, enabled: Bool = true) -> Reminder {
        let minutes = switch type {
        case .logFood: 22 * 60
        case .logSleep: 9 * 60
        case .logWeight: 8 * 60
        case .checkIn: 21 * 60
        case .logWorkout, .weeklyRecap: 19 * 60
        case .noWorkout, .windDown: 18 * 60
        }
        var r = Reminder(type: type, enabled: enabled, minutes: minutes)
        if type == .weeklyRecap { r.weekdays = [1] }
        if type == .logWeight { r.weekdays = [2] }
        return r
    }

    /// The saved list. A kind that no longer exists (the old walking nudge) is dropped, the rest kept.
    static func decodeList(_ data: Data) -> [Reminder]? {
        struct Saved: Decodable {
            var reminder: Reminder?
            init(from decoder: Decoder) { reminder = try? Reminder(from: decoder) }
        }
        return (try? JSONDecoder().decode([Saved].self, from: data))?.compactMap(\.reminder)
    }

    /// A new install: only the food reminder is on.
    static var defaults: [Reminder] {
        [make(.logFood), make(.logSleep, enabled: false), make(.weeklyRecap, enabled: false), make(.checkIn, enabled: false)]
    }

    /// The meal you'd have had by the reminder's time.
    var meal: MealType {
        minutes < 11 * 60 ? .breakfast : minutes < 17 * 60 ? .lunch : .dinner
    }

    /// What "only if…" checks, e.g. "no dinner".
    var conditionShort: String? {
        guard type.isLog, onlyIfMissing else { return nil }
        return switch type {
        case .logFood: "only if no \(meal.rawValue)"
        case .logWeight: "only if not weighed that week"
        default: "only if not logged"
        }
    }

    var conditionLong: String {
        switch type {
        case .logFood: "Only if I haven't logged \(meal.rawValue)"
        case .logSleep: "Only if I haven't logged my sleep"
        case .logWorkout: "Only if I haven't logged a workout"
        case .logWeight: "Only if I haven't weighed in that week"
        default: ""
        }
    }

    var daysText: String {
        if weekdays.count == 7 { return "every day" }
        if weekdays == [2, 3, 4, 5, 6] { return "weekdays" }
        if weekdays == [1, 7] { return "weekends" }
        let cal = Calendar.current
        if weekdays.count == 1, let day = weekdays.first { return "\(cal.standaloneWeekdaySymbols[day - 1])s" }
        return [2, 3, 4, 5, 6, 7, 1].filter(weekdays.contains).map { cal.shortStandaloneWeekdaySymbols[$0 - 1] }
            .joined(separator: ", ")
    }
}
