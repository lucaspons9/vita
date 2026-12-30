import Foundation

/// The period picked at the top of Stats.
enum StatsPeriod: Hashable, CaseIterable {
    case week, month, quarter

    var title: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .quarter: "3 months"
        }
    }

    var days: Int {
        switch self {
        case .week: 7
        case .month: 30
        case .quarter: 90
        }
    }

    /// "than last week"
    var previous: String {
        switch self {
        case .week: "the week before"
        case .month: "the month before"
        case .quarter: "the 3 months before"
        }
    }
}

/// The four things Stats follows.
enum StatsArea: String, CaseIterable, Identifiable {
    case sleep, activity, food, body
    var id: String { rawValue }
}

/// One area over the picked period.
struct AreaSeries {
    var area: StatsArea
    /// One per day with a value; per calendar week over 3 months. Oldest first.
    var bars: [DayStat] = []
    /// One per day with a value, oldest first, never grouped.
    var daily: [DayStat] = []
    var average: Double?
    /// The period before, with at least 3 recorded days.
    var previous: Double?
    /// The line on the chart: your goal, or for the body your usual. 0 for none.
    var goal: Double = 0
    var daysOnGoal = 0
    /// Activity counts steps unless there are only distances.
    var bySteps = true
    /// The dates the chart covers.
    var range: ClosedRange<Date> = Date.distantPast...Date.distantFuture

    var change: Double? {
        guard let average, let previous else { return nil }
        return average - previous
    }

    /// Smaller than this is "about the same".
    private var threshold: Double {
        switch area {
        case .sleep: 0.25
        case .activity: bySteps ? 700 : 500
        case .food: 120
        case .body: 1.5
        }
    }

    /// -1, 0 or 1; nil with nothing to compare.
    var direction: Int? { change.map { abs($0) < threshold ? 0 : $0 > 0 ? 1 : -1 } }

    var headline: String {
        guard average != nil else { return "Nothing recorded yet" }
        guard let direction else {
            return switch area {
            case .sleep: "Your sleep"
            case .activity: "Your movement"
            case .food: "Your food"
            case .body: "Your resting heart rate"
            }
        }
        return switch area {
        case .sleep: ["You're sleeping less", "Your sleep is about the same", "You're sleeping more"][direction + 1]
        case .activity: ["You're moving less", "You're moving about the same", "You're moving more"][direction + 1]
        case .food: ["You're eating less", "You're eating about the same", "You're eating more"][direction + 1]
        case .body: ["Your resting heart rate is down", "Your resting heart rate is steady", "Your resting heart rate is up"][direction + 1]
        }
    }

    func format(_ value: Double) -> String {
        switch area {
        case .sleep: Insights.formatHours(value)
        case .activity: bySteps ? "\(Int(value.rounded()).formatted()) steps" : formatMeters(value)
        case .food: "\(Int(value.rounded()).formatted()) kcal"
        case .body: "\(Int(value.rounded())) bpm"
        }
    }

    /// "7h 10m a night · 20 min more than the week before"
    func detail(_ period: StatsPeriod) -> String {
        guard let average else { return "" }
        let per = switch area {
        case .sleep: " a night"
        case .activity, .food: " a day"
        case .body: ""
        }
        var out = format(average) + per
        if let change, direction != 0 {
            let amount = area == .body ? "\(max(Int(abs(change).rounded()), 1)) bpm" : format(abs(change))
            let word = area == .body ? (change > 0 ? "higher" : "lower") : (change > 0 ? "more" : "less")
            out += " · \(amount) \(word) than \(period.previous)"
        }
        return out
    }

    /// "4 of 7 nights on goal"
    var goalLine: String? {
        guard area != .body, goal > 0, !daily.isEmpty else { return nil }
        let unit = area == .sleep ? "nights" : "days"
        return "\(daysOnGoal) of \(daily.count) \(unit) on goal"
    }

    func met(_ value: Double) -> Bool {
        switch area {
        case .sleep: value >= goal - 0.25
        case .activity: value >= goal * 0.95
        case .food: abs(value - goal) <= goal * 0.1
        case .body: true
        }
    }
}

enum StatsData {
    /// The app's day summaries without the nights it only assumed (your usual night when nothing was recorded):
    /// Stats and the coach only read what was measured or entered.
    @MainActor
    static func days(_ state: AppState) -> [DaySummary] {
        state.daySummaries().map { day in
            guard day.sleepHours > 0, state.sleepSource(for: day.date) == .assumed else { return day }
            var day = day
            day.sleepHours = 0
            return day
        }
    }

    static func series(_ days: [DaySummary], area: StatsArea, period: StatsPeriod, goals: InsightGoals,
                       today: Date = .now, calendar cal: Calendar = .vita) -> AreaSeries {
        var out = AreaSeries(area: area)
        out.bySteps = goals.steps > 0 && (days.contains { $0.steps > 0 } || !days.contains { $0.walkMeters > 0 })
        // Steps and food are still adding up today.
        let first = area == .sleep || area == .body ? 0 : 1
        let start = cal.startOfDay(for: today)
        func value(_ d: DaySummary) -> Double? {
            switch area {
            case .sleep: d.sleepHours > 0 ? d.sleepHours : nil
            case .activity: out.bySteps ? (d.steps > 0 ? Double(d.steps) : nil) : (d.walkMeters > 0 ? Double(d.walkMeters) : nil)
            // Only days with at least two meals say anything about calories.
            case .food: d.mealCount >= 2 ? Double(d.calories) : nil
            case .body: d.restingHeartRate
            }
        }
        func values(_ from: Int, _ to: Int) -> [DayStat] {
            Insights.window(days, from, to, today: today, calendar: cal)
                .compactMap { d in value(d).map { DayStat(date: cal.startOfDay(for: d.date), value: $0) } }
                .sorted { $0.date < $1.date }
        }
        func mean(_ xs: [DayStat]) -> Double? { xs.isEmpty ? nil : xs.reduce(0) { $0 + $1.value } / Double(xs.count) }

        out.daily = values(first, first + period.days - 1)
        out.average = mean(out.daily)
        let before = values(first + period.days, first + 2 * period.days - 1)
        out.previous = before.count >= 3 ? mean(before) : nil

        switch area {
        case .sleep: out.goal = goals.sleepHours
        case .activity: out.goal = Double(out.bySteps ? goals.steps : goals.walkMeters)
        case .food: out.goal = Double(goals.calories)
        case .body:
            // Your usual: everything recorded in the last 90 days, once there are two weeks of it.
            let all = values(0, 89)
            out.goal = all.count >= 14 ? mean(all) ?? 0 : 0
        }
        out.daysOnGoal = out.goal > 0 ? out.daily.filter { out.met($0.value) }.count : 0

        if period == .quarter {
            let weeks = Dictionary(grouping: out.daily) { cal.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
            out.bars = weeks.map { DayStat(date: $0.key, value: mean($0.value) ?? 0) }.sorted { $0.date < $1.date }
        } else {
            out.bars = out.daily
        }

        if let oldest = cal.date(byAdding: .day, value: -(first + period.days - 1), to: start),
           let end = cal.date(byAdding: .day, value: 1 - first, to: start) {
            let from = period == .quarter ? cal.dateInterval(of: .weekOfYear, for: oldest)?.start ?? oldest : oldest
            out.range = from...end
        }
        return out
    }

    /// Weekly averages over everything recorded, oldest first, for the coach.
    static func weekly(_ days: [DaySummary], value: (DaySummary) -> Double?) -> [(week: Date, value: Double)] {
        let cal = Calendar.vita
        var byWeek: [Date: [Double]] = [:]
        for day in days {
            guard let v = value(day), let week = cal.dateInterval(of: .weekOfYear, for: day.date)?.start else { continue }
            byWeek[week, default: []].append(v)
        }
        return byWeek.sorted { $0.key < $1.key }.map { (week: $0.key, value: $0.value.reduce(0, +) / Double($0.value.count)) }
    }
}
