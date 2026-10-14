import Foundation

/// Everything Stats needs to know about one day.
struct DaySummary: Equatable {
    var date: Date
    /// nil when nothing was recorded that day.
    var score: VitaScore?
    var sleepHours: Double = 0
    var steps: Int = 0
    var workoutMinutes: Int = 0
    var calories: Int = 0
    var protein: Int = 0
    var mealCount: Int = 0
}

struct InsightGoals: Equatable {
    var sleepHours: Double
    var steps: Int
    var calories: Int
    var protein: Int
    var weeklyWorkoutMinutes: Int
}

/// Plain-language insights over the user's history. Pure functions, so they're easy to test.
enum Insights {
    // MARK: This week vs last week

    enum Metric: CaseIterable { case score, sleep, workouts, calories }

    struct Comparison: Equatable {
        var metric: Metric
        var current: Double?
        var previous: Double?
        /// ▲ / ▼, nil when there's nothing to compare or the change is negligible.
        var up: Bool?
        /// Whether the change moves toward the goal (nil when neutral).
        var better: Bool?
        var value: String
        var sentence: String
    }

    /// Last 7 days (ending today) against the 7 before. Today's score and calories are left out of averages
    /// because the day isn't over; sleep (last night) and workout minutes already count.
    static func weekComparison(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> [Comparison] {
        let start = cal.startOfDay(for: today)
        func window(_ from: Int, _ to: Int) -> [DaySummary] {
            days.filter {
                let offset = cal.dateComponents([.day], from: cal.startOfDay(for: $0.date), to: start).day ?? -1
                return offset >= from && offset <= to
            }
        }
        let this = window(0, 6), last = window(7, 13)
        let isToday = { (d: DaySummary) in cal.isDate(d.date, inSameDayAs: today) }

        func avg(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
        func scoreAvg(_ ds: [DaySummary]) -> Double? { avg(ds.filter { !isToday($0) }.compactMap { $0.score.map { Double($0.total) } }) }
        func sleepAvg(_ ds: [DaySummary]) -> Double? { avg(ds.filter { $0.sleepHours > 0 }.map(\.sleepHours)) }
        func kcalAvg(_ ds: [DaySummary]) -> Double? { avg(ds.filter { !isToday($0) && $0.calories > 0 }.map { Double($0.calories) }) }
        func workoutTotal(_ ds: [DaySummary]) -> Double? {
            ds.contains { $0.score != nil || $0.workoutMinutes > 0 } ? Double(ds.reduce(0) { $0 + $1.workoutMinutes }) : nil
        }

        return Metric.allCases.map { m in
            switch m {
            case .score:
                return compare(m, scoreAvg(this), scoreAvg(last), threshold: 1, format: { "\(Int($0.rounded()))" },
                               change: { "\(Int($0.rounded())) points" }, more: "higher", less: "lower",
                               better: { $0 > $1 })
            case .sleep:
                return compare(m, sleepAvg(this), sleepAvg(last), threshold: 5 / 60, format: formatHours,
                               change: { formatDuration(minutes: Int(($0 * 60 / 5).rounded()) * 5) }, more: "more", less: "less",
                               better: { abs($0 - goals.sleepHours) < abs($1 - goals.sleepHours) }, suffix: " avg")
            case .workouts:
                return compare(m, workoutTotal(this), workoutTotal(last), threshold: 1, format: { formatDuration(minutes: Int($0)) },
                               change: { formatDuration(minutes: Int($0.rounded())) }, more: "more", less: "less",
                               better: { $0 > $1 })
            case .calories:
                return compare(m, kcalAvg(this), kcalAvg(last), threshold: 30, format: { "\((Int(($0 / 10).rounded()) * 10).formatted()) kcal" },
                               change: { "\((Int(($0 / 10).rounded()) * 10).formatted()) kcal" }, more: "more", less: "less",
                               better: { abs($0 - Double(goals.calories)) < abs($1 - Double(goals.calories)) }, suffix: " avg")
            }
        }
    }

    private static func compare(_ metric: Metric, _ current: Double?, _ previous: Double?, threshold: Double,
                                format: (Double) -> String, change: (Double) -> String, more: String, less: String,
                                better: (Double, Double) -> Bool, suffix: String = "") -> Comparison {
        guard let current else {
            return Comparison(metric: metric, current: nil, previous: previous, value: "–", sentence: "Nothing logged this week")
        }
        guard let previous else {
            return Comparison(metric: metric, current: current, previous: nil, value: format(current) + suffix,
                              sentence: "Nothing to compare with yet")
        }
        let diff = current - previous
        guard abs(diff) >= threshold else {
            return Comparison(metric: metric, current: current, previous: previous, value: format(current) + suffix,
                              sentence: "Same as last week")
        }
        return Comparison(metric: metric, current: current, previous: previous, up: diff > 0,
                          better: better(current, previous), value: format(current) + suffix,
                          sentence: "\(change(abs(diff))) \(diff > 0 ? more : less) than last week")
    }

    // MARK: Streaks

    /// Consecutive days with food logged, ending today (or yesterday if today has nothing yet).
    static func foodStreak(_ days: [DaySummary], today: Date, calendar cal: Calendar = .current) -> Int {
        let logged = Set(days.filter { $0.mealCount > 0 }.map { cal.startOfDay(for: $0.date) })
        var day = cal.startOfDay(for: today)
        if !logged.contains(day) { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        var streak = 0
        while logged.contains(day) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return streak
    }

    struct WorkoutWeeks: Equatable {
        /// Consecutive weeks hitting the goal; the current week only counts once it's hit.
        var streak: Int
        var thisWeekMinutes: Int
        var lastWeekMinutes: Int
        var goal: Int
    }

    static func workoutWeeks(_ days: [DaySummary], goal: Int, today: Date, since: Date? = nil, calendar cal: Calendar = .current) -> WorkoutWeeks {
        func minutes(inWeekOf date: Date) -> Int? {
            guard let week = cal.dateInterval(of: .weekOfYear, for: date) else { return nil }
            return days.filter { week.contains($0.date) }.reduce(0) { $0 + $1.workoutMinutes }
        }
        let thisWeek = minutes(inWeekOf: today) ?? 0
        let lastWeekDate = cal.date(byAdding: .weekOfYear, value: -1, to: today) ?? today
        let lastWeek = minutes(inWeekOf: lastWeekDate) ?? 0
        let earliest = since ?? days.map(\.date).min() ?? today

        var streak = thisWeek >= goal && goal > 0 ? 1 : 0
        var date = lastWeekDate
        while goal > 0, let week = cal.dateInterval(of: .weekOfYear, for: date), week.end > earliest,
              let m = minutes(inWeekOf: date), m >= goal {
            streak += 1
            date = cal.date(byAdding: .weekOfYear, value: -1, to: date) ?? week.start
        }
        return WorkoutWeeks(streak: streak, thisWeekMinutes: thisWeek, lastWeekMinutes: lastWeek, goal: goal)
    }

    // MARK: Best and worst day

    struct DayHighlight: Equatable {
        var day: DaySummary
        var reason: String
    }

    /// Best and worst finished day this month by Vita Score; nil until there are two scored days.
    static func bestAndWorst(_ days: [DaySummary], goals: InsightGoals, today: Date,
                             calendar cal: Calendar = .current) -> (best: DayHighlight, worst: DayHighlight)? {
        let month = days.filter {
            $0.score != nil && cal.isDate($0.date, equalTo: today, toGranularity: .month)
                && cal.startOfDay(for: $0.date) < cal.startOfDay(for: today)
        }
        guard month.count >= 2,
              let best = month.max(by: { ($0.score?.total ?? 0, $0.date) < ($1.score?.total ?? 0, $1.date) }),
              let worst = month.min(by: { ($0.score?.total ?? 0, $0.date) < ($1.score?.total ?? 0, $1.date) }),
              best.date != worst.date
        else { return nil }
        return (DayHighlight(day: best, reason: bestReason(best, goals: goals)),
                DayHighlight(day: worst, reason: worstReason(worst, goals: goals)))
    }

    static func bestReason(_ d: DaySummary, goals: InsightGoals) -> String {
        guard let score = d.score else { return "" }
        if score.weakest == nil { return "Sleep, activity and food all on track" }
        let parts = VitaScore.Part.allCases.compactMap { p in score.value(p).map { (p, $0) } }
        guard let top = parts.max(by: { $0.1 < $1.1 }) else { return "" }
        return "Strongest: \(detail(top.0, d, goals: goals))"
    }

    static func worstReason(_ d: DaySummary, goals: InsightGoals) -> String {
        guard let score = d.score else { return "" }
        let parts = VitaScore.Part.allCases.compactMap { p in score.value(p).map { (p, $0) } }
        guard let low = parts.min(by: { $0.1 < $1.1 }) else { return "" }
        if score.weakest == nil { return "Still a solid day" }
        switch low.0 {
        case .sleep: return "Short sleep: \(formatHours(d.sleepHours))"
        case .activity: return d.workoutMinutes > 0 ? "Little movement: \(d.steps.formatted()) steps" : "Little movement: \(d.steps.formatted()) steps, no workout"
        case .food:
            let diff = d.calories - goals.calories
            if abs(diff) >= 100 { return "Food off plan: \(d.calories.formatted()) kcal, \(abs(diff).formatted()) \(diff > 0 ? "over" : "under")" }
            return "Food off plan: low protein (\(d.protein) g)"
        }
    }

    private static func detail(_ part: VitaScore.Part, _ d: DaySummary, goals: InsightGoals) -> String {
        switch part {
        case .sleep: "slept \(formatHours(d.sleepHours))"
        case .activity: d.workoutMinutes > 0 ? "\(d.workoutMinutes) min workout" : "\(d.steps.formatted()) steps"
        case .food: "\(d.calories.formatted()) kcal, on plan"
        }
    }

    // MARK: Food

    struct FoodCount: Equatable {
        var name: String
        var count: Int
    }

    /// Most logged food items over the last `days` days, by name (case-insensitive).
    static func topFoods(_ meals: [Meal], days: Int = 30, limit: Int = 3, today: Date, calendar cal: Calendar = .current) -> [FoodCount] {
        guard let since = cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: today)) else { return [] }
        var counts: [String: (name: String, count: Int, last: Date)] = [:]
        for meal in meals where meal.date >= since {
            for item in meal.items {
                let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let key = name.lowercased()
                let current = counts[key]
                counts[key] = (current?.name ?? name, (current?.count ?? 0) + 1, max(current?.last ?? .distantPast, meal.date))
            }
        }
        return counts.values
            .sorted { ($0.count, $0.last) > ($1.count, $1.last) }
            .prefix(limit)
            .map { FoodCount(name: $0.name, count: $0.count) }
    }

    struct ProteinDays: Equatable {
        var hit: Int
        var logged: Int
    }

    /// Finished days (last `days` days) with food logged that reached 90% of the protein goal.
    static func proteinDays(_ days: [DaySummary], goal: Int, window: Int = 30, today: Date, calendar cal: Calendar = .current) -> ProteinDays {
        let start = cal.startOfDay(for: today)
        guard let since = cal.date(byAdding: .day, value: -window, to: start) else { return ProteinDays(hit: 0, logged: 0) }
        let logged = days.filter { $0.mealCount > 0 && $0.date >= since && cal.startOfDay(for: $0.date) < start }
        let hit = logged.filter { Double($0.protein) >= Double(goal) * 0.9 }.count
        return ProteinDays(hit: hit, logged: logged.count)
    }

    // MARK: Formatting

    static func formatHours(_ h: Double) -> String { formatDuration(minutes: Int((h * 60).rounded())) }

    static func formatDuration(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
