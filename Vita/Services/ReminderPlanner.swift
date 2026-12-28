import Foundation

/// What the app knows when it plans notifications.
struct ReminderContext {
    var now: Date
    var calendar: Calendar = .current
    /// Meals logged (or skipped) today.
    var mealsToday: Set<MealType> = []
    var sleptLogged = false
    var workedOutToday = false
    var weighedAt: Date?
    /// Last workout, or when tracking started.
    var lastWorkout: Date
    /// Nil without Apple Health: no walking nudge then.
    var walkedMeters: Int?
    var walkGoalMeters = 0
    /// Minutes after midnight.
    var bedMinutes = 23 * 60
    var todaySummary = ""
    /// This week so far.
    var weekSummary = ""
}

struct PlannedNotification: Equatable {
    var type: ReminderType
    var title: String
    var body: String
    var components: DateComponents
    var repeats: Bool
    /// Next time it fires (dated ones only).
    var date: Date = .distantPast
}

/// Turns the reminders into notifications. Ones that always go out repeat on their own. Ones that depend on your
/// data are dated, a month ahead, and re-planned after every log, so today's can be dropped.
enum ReminderPlanner {
    static let daysAhead = 30
    /// iOS keeps 64 pending notifications per app.
    static let limit = 60

    static func plan(_ reminders: [Reminder], _ c: ReminderContext) -> [PlannedNotification] {
        var repeating: [PlannedNotification] = []
        var dated: [PlannedNotification] = []
        for r in reminders where r.enabled {
            if r.type == .windDown || (r.type.isLog && !r.onlyIfMissing) {
                repeating += self.repeating(r, c)
            } else {
                dated += self.dated(r, c)
            }
        }
        repeating = Array(repeating.prefix(limit))
        return repeating + dated.sorted { $0.date < $1.date }.prefix(limit - repeating.count)
    }

    static func windDownMinutes(bedMinutes: Int) -> Int { (bedMinutes - 30 + 24 * 60) % (24 * 60) }

    /// Title and text. `today` is false for later days, whose numbers aren't known yet.
    static func message(_ r: Reminder, _ c: ReminderContext, today: Bool) -> (title: String, body: String) {
        switch r.type {
        case .logFood:
            ("Log what you ate", r.onlyIfMissing ? "\(r.meal.title) is still missing. Tap to log it." : "Add today's food. Tap to log it.")
        case .logSleep: ("Log your sleep", "How long did you sleep last night?")
        case .logWorkout: ("Log your workout", "Did you train today? Tap to log it.")
        case .logWeight: ("Weigh in", "Add your weight to keep your plan right.")
        case .checkIn:
            ("How did today go?", today ? "\(c.todaySummary). Tap to adjust anything."
                                        : "A quick look at sleep, activity and food. Tap to adjust anything.")
        case .weeklyRecap: ("Your week", today ? c.weekSummary : "See how your sleep, walking and workouts went.")
        case .walking:
            ("Time for a walk?", today ? "\((Double(c.walkedMeters ?? 0) / 1000).formatted(.number.precision(.fractionLength(1)))) km of \((Double(c.walkGoalMeters) / 1000).formatted(.number.precision(.fractionLength(1)))) km so far today."
                                       : "Check how far you've walked today.")
        case .windDown: ("Time to wind down", "Bedtime is in 30 minutes.")
        case .noWorkout: ("Time to move?", "No workout logged for a few days.")
        }
    }

    private static func repeating(_ r: Reminder, _ c: ReminderContext) -> [PlannedNotification] {
        let minutes = r.type == .windDown ? windDownMinutes(bedMinutes: c.bedMinutes) : r.minutes
        let text = message(r, c, today: false)
        let days: [Int?] = r.weekdays.count == 7 ? [nil] : r.weekdays.sorted().map { $0 }
        return days.map {
            PlannedNotification(type: r.type, title: text.title, body: text.body,
                                components: DateComponents(hour: minutes / 60, minute: minutes % 60, weekday: $0), repeats: true)
        }
    }

    private static func dated(_ r: Reminder, _ c: ReminderContext) -> [PlannedNotification] {
        let cal = c.calendar
        let today = cal.startOfDay(for: c.now)
        return (0..<daysAhead).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  r.weekdays.contains(cal.component(.weekday, from: day)),
                  let fire = cal.date(bySettingHour: r.minutes / 60, minute: r.minutes % 60, second: 0, of: day),
                  fire > c.now, wanted(r, on: day, isToday: offset == 0, c) else { return nil }
            // The recap's numbers hold for any day left in this week.
            let known = r.type == .weeklyRecap ? sameWeek(day, c.now, cal) : offset == 0
            let text = message(r, c, today: known)
            return PlannedNotification(type: r.type, title: text.title, body: text.body,
                                       components: cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
                                       repeats: false, date: fire)
        }
    }

    private static func wanted(_ r: Reminder, on day: Date, isToday: Bool, _ c: ReminderContext) -> Bool {
        switch r.type {
        case .logFood: return !(isToday && c.mealsToday.contains(r.meal))
        case .logSleep: return !(isToday && c.sleptLogged)
        case .logWorkout: return !(isToday && c.workedOutToday)
        case .logWeight:
            guard let weighed = c.weighedAt else { return true }
            return !sameWeek(day, weighed, c.calendar)
        case .walking:
            guard let walked = c.walkedMeters else { return false }
            return !isToday || walked < c.walkGoalMeters / 2
        case .noWorkout:
            let cal = c.calendar
            let gap = cal.dateComponents([.day], from: cal.startOfDay(for: c.lastWorkout), to: day).day ?? 0
            return gap >= 3
        case .checkIn, .weeklyRecap, .windDown: return true
        }
    }

    /// Weeks run Monday to Sunday.
    private static func sameWeek(_ a: Date, _ b: Date, _ calendar: Calendar) -> Bool {
        var cal = calendar
        cal.firstWeekday = 2
        return cal.isDate(a, equalTo: b, toGranularity: .weekOfYear)
    }
}
