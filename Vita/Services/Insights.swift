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

    /// The score of a finished day, only when at least 2 of its 3 parts have data,
    /// so a day with just steps can't pass as a perfect day.
    var ratedScore: Int? {
        guard let score, score.partCount >= 2 else { return nil }
        return score.total
    }
}

struct InsightGoals: Equatable {
    var sleepHours: Double
    var steps: Int
    var calories: Int
    var weeklyWorkoutMinutes: Int
}

/// Month-over-month progress. Pure functions, so they're easy to test.
enum Insights {
    enum Metric: String, CaseIterable, Hashable {
        case score, sleep, move, steps, food

        /// Changes smaller than this read as "same".
        var threshold: Double {
            switch self {
            case .score: 1
            case .sleep: 5.0 / 60
            case .move: 5
            case .steps: 100
            case .food: 1
            }
        }
    }

    /// A run of `days` days starting at `start` (the 1st of a month).
    struct Period: Equatable {
        var start: Date
        var days: Int

        func contains(_ date: Date, calendar cal: Calendar) -> Bool {
            let day = cal.startOfDay(for: date)
            guard let end = cal.date(byAdding: .day, value: days, to: start) else { return false }
            return day >= start && day < end
        }

        func isWholeMonth(calendar cal: Calendar) -> Bool { days >= cal.daysInMonth(of: start) }

        /// "October", "Oct 1" or "Oct 1–14".
        func label(calendar cal: Calendar) -> String {
            var style = Date.FormatStyle.dateTime.month(isWholeMonth(calendar: cal) ? .wide : .abbreviated)
            style.timeZone = cal.timeZone
            let month = start.formatted(style)
            if isWholeMonth(calendar: cal) { return month }
            return days == 1 ? "\(month) 1" : "\(month) 1–\(days)"
        }

        func monthName(calendar cal: Calendar) -> String {
            var style = Date.FormatStyle.dateTime.month(.wide)
            style.timeZone = cal.timeZone
            return start.formatted(style)
        }
    }

    /// This month's finished days and the same days of last month (Oct 1–14 vs Sep 1–14).
    /// On the 1st there's nothing finished yet, so it's last month in full vs the month before.
    static func periods(today: Date, calendar cal: Calendar = .current) -> (current: Period, previous: Period) {
        let todayStart = cal.startOfDay(for: today)
        let monthStart = cal.startOfMonth(for: today)
        let finished = cal.dateComponents([.day], from: monthStart, to: todayStart).day ?? 0
        let currentStart = finished > 0 ? monthStart : cal.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        let span = finished > 0 ? finished : cal.daysInMonth(of: currentStart)
        let previousStart = cal.date(byAdding: .month, value: -1, to: currentStart) ?? currentStart
        return (Period(start: currentStart, days: span),
                Period(start: previousStart, days: min(span, cal.daysInMonth(of: previousStart))))
    }

    struct MonthValue: Equatable {
        var month: Date
        /// nil when that month has no data for the metric.
        var value: Double?
    }

    enum Trend: Equatable { case up, down, same }

    struct Progress: Equatable {
        var metric: Metric
        var current: Double
        /// Same span of last month; nil when there's nothing to compare with.
        var previous: Double?
        /// Last 6 months, oldest first, the current period last. Food is the share of days on target here,
        /// so a half-finished month isn't drawn as a drop.
        var history: [MonthValue]
        /// Whether the change is good news (nil when there's no change to judge).
        var better: Bool?

        var change: Double? { previous.map { current - $0 } }

        var trend: Trend? {
            guard let change else { return nil }
            if abs(change) < metric.threshold { return .same }
            return change > 0 ? .up : .down
        }
    }

    struct MonthReport: Equatable {
        var current: Period
        var previous: Period
        /// Average Vita Score of rated days; nil when no day had enough data.
        var score: Progress?
        /// Sleep, move, steps and food, leaving out the ones with no data this month.
        var metrics: [Progress]
        /// When nothing can be compared yet: the first day a comparison will be possible.
        var comparisonStarts: Date?

        var hasComparison: Bool { ([score] + metrics).contains { $0?.previous != nil } }
    }

    static func monthReport(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> MonthReport {
        let (current, previous) = periods(today: today, calendar: cal)
        func slice(_ p: Period) -> [DaySummary] { days.filter { p.contains($0.date, calendar: cal) } }
        let currentDays = slice(current), previousDays = slice(previous)
        let months: [Period] = (0..<6).reversed().map { back in
            guard back > 0, let start = cal.date(byAdding: .month, value: -back, to: current.start) else { return current }
            return Period(start: start, days: cal.daysInMonth(of: start))
        }
        let monthDays = months.map(slice)

        func progress(_ metric: Metric) -> Progress? {
            guard let now = value(metric, currentDays, goals: goals) else { return nil }
            let before = value(metric, previousDays, goals: goals)
            // No workouts this month or last: nothing to show.
            if metric == .move, now == 0, (before ?? 0) == 0 { return nil }
            let history = zip(months, monthDays).map { MonthValue(month: $0.start, value: chartValue(metric, $1, goals: goals)) }
            var p = Progress(metric: metric, current: now, previous: before, history: history)
            if let before, p.trend != .same {
                p.better = metric == .sleep
                    ? abs(now - goals.sleepHours) < abs(before - goals.sleepHours)
                    : now > before
            }
            return p
        }

        var report = MonthReport(current: current, previous: previous, score: progress(.score),
                                 metrics: [Metric.sleep, .move, .steps, .food].compactMap(progress))
        if !report.hasComparison {
            report.comparisonStarts = firstComparisonDay(days, after: today, calendar: cal)
        }
        return report
    }

    /// The metric over some days, nil when they hold no data for it.
    static func value(_ metric: Metric, _ days: [DaySummary], goals: InsightGoals) -> Double? {
        func avg(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }
        switch metric {
        case .score:
            return avg(days.compactMap { $0.ratedScore.map(Double.init) })
        case .sleep:
            return avg(days.filter { $0.sleepHours > 0 }.map(\.sleepHours))
        case .steps:
            return avg(days.filter { $0.steps > 0 }.map { Double($0.steps) })
        case .move:
            // Rest days count as zero, but only days since tracking started (summaries begin there).
            guard days.contains(where: { $0.score != nil }) else { return nil }
            return Double(days.reduce(0) { $0 + $1.workoutMinutes }) / Double(days.count) * 7
        case .food:
            guard days.contains(where: { $0.mealCount > 0 }) else { return nil }
            return Double(days.filter { onCalorieTarget($0, goal: goals.calories) }.count)
        }
    }

    private static func chartValue(_ metric: Metric, _ days: [DaySummary], goals: InsightGoals) -> Double? {
        guard let v = value(metric, days, goals: goals) else { return nil }
        return metric == .food ? v / Double(max(days.count, 1)) : v
    }

    /// Calories within 10% of the goal, like Home's "days on target".
    static func onCalorieTarget(_ day: DaySummary, goal: Int) -> Bool {
        day.calories > 0 && goal > 0 && abs(Double(day.calories) / Double(goal) - 1) <= 0.1
    }

    /// The first day after `today` whose comparison period already holds data, assuming the user keeps logging.
    static func firstComparisonDay(_ days: [DaySummary], after today: Date, calendar cal: Calendar = .current) -> Date? {
        let logged = days.filter { $0.score != nil }.map(\.date)
        guard !logged.isEmpty else { return nil }
        let start = cal.startOfDay(for: today)
        for offset in 1...93 {
            guard let day = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            let previous = periods(today: day, calendar: cal).previous
            if logged.contains(where: { previous.contains($0, calendar: cal) }) { return day }
        }
        return nil
    }

    // MARK: Formatting

    static func formatHours(_ h: Double) -> String { formatDuration(minutes: Int((h * 60).rounded())) }

    static func formatDuration(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        self.date(from: dateComponents([.year, .month], from: date)) ?? startOfDay(for: date)
    }

    func daysInMonth(of date: Date) -> Int { range(of: .day, in: .month, for: date)?.count ?? 30 }
}
