import SwiftUI

struct StatsTitle: View {
    var title: String
    var trailing: String?

    init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 18, weight: .bold))
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 12.5)).foregroundStyle(Palette.secondary) }
        }
        .padding(.top, 10)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A line without axes. `minSpan` keeps tiny day-to-day noise looking flat.
struct Sparkline: Shape {
    var points: [CGPoint]
    var minSpan: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let values = points.map { Double($0.y) }
        guard points.count > 1, let lo = values.min(), let hi = values.max() else { return path }
        let span = max(hi - lo, minSpan, 0.001)
        let mid = (lo + hi) / 2
        for (i, p) in points.enumerated() {
            let at = CGPoint(x: rect.minX + p.x * rect.width,
                             y: rect.midY - CGFloat((Double(p.y) - mid) / span) * rect.height)
            if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
        }
        return path
    }
}

// MARK: Progress

private enum ProgressArea: String, CaseIterable, Identifiable {
    case body, sleep, activity, food
    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .body: "heart.fill"
        case .sleep: "moon.fill"
        case .activity: "figure.walk"
        case .food: "fork.knife"
        }
    }

    var color: Color {
        switch self {
        case .body: Palette.protein
        case .sleep: Palette.sleep
        case .activity: Palette.steps
        case .food: Palette.food
        }
    }
}

/// One row per area: a trend line, the period's average and an arrow. Tapping opens the area's detail.
struct ProgressCard: View {
    var days: [DaySummary]
    var goals: InsightGoals
    var period: StatsPeriod

    private struct Row {
        var trend: StatsTrend
        var value: String
        /// Smallest change that isn't "about the same".
        var threshold: Double
        /// Whether a change in this direction is good news.
        var good: Bool
    }

    var body: some View {
        Card(padding: 6) {
            VStack(spacing: 0) {
                ForEach(ProgressArea.allCases) { area in
                    NavigationLink {
                        detail(area).toolbar(.visible, for: .navigationBar)
                    } label: {
                        line(area, row(area))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("progress-\(area.rawValue)")
                    if area != ProgressArea.allCases.last { Divider().padding(.leading, 52) }
                }
            }
        }
    }

    @ViewBuilder
    private func detail(_ area: ProgressArea) -> some View {
        switch area {
        case .body: BodyDetailView(day: .now)
        case .sleep: SleepDetailView(day: .now)
        case .activity: ActivityDetailView(day: .now)
        case .food: FoodDetailView(day: .now)
        }
    }

    private func row(_ area: ProgressArea) -> Row {
        switch area {
        case .body:
            let t = StatsData.trend(days, period: period, includeToday: true) { $0.restingHeartRate }
            return Row(trend: t, value: t.average.map { "\(Int($0.rounded())) bpm resting" } ?? "No data yet",
                       threshold: 1.5, good: (t.change ?? 0) < 0)
        case .sleep:
            let t = StatsData.trend(days, period: period, includeToday: true) { $0.sleepHours > 0 ? $0.sleepHours : nil }
            return Row(trend: t, value: t.average.map { "\(Insights.formatHours($0)) a night" } ?? "No data yet",
                       threshold: 0.2, good: (t.change ?? 0) > 0)
        case .activity:
            let steps = StatsData.trend(days, period: period, includeToday: false) { $0.steps > 0 ? Double($0.steps) : nil }
            if let average = steps.average {
                return Row(trend: steps, value: "\(Int(average.rounded()).formatted()) steps a day",
                           threshold: 500, good: (steps.change ?? 0) > 0)
            }
            let t = StatsData.trend(days, period: period, includeToday: false) { $0.walkMeters > 0 ? Double($0.walkMeters) : nil }
            return Row(trend: t, value: t.average.map { "\(formatMeters($0)) a day" } ?? "No data yet",
                       threshold: 350, good: (t.change ?? 0) > 0)
        case .food:
            // Only days with at least two meals say anything about calories.
            let t = StatsData.trend(days, period: period, includeToday: false) { $0.mealCount >= 2 ? Double($0.calories) : nil }
            // Good when the average got closer to the goal.
            let goal = Double(goals.calories)
            let good = t.average.map { abs($0 - goal) < abs($0 - (t.change ?? 0) - goal) } ?? false
            return Row(trend: t, value: t.average.map { "\(Int($0.rounded()).formatted()) kcal a day" } ?? "No data yet",
                       threshold: 100, good: good)
        }
    }

    private func line(_ area: ProgressArea, _ row: Row) -> some View {
        let change = row.trend.change
        let flat = change.map { abs($0) < row.threshold } ?? true
        let arrow = change == nil ? "minus" : flat ? "arrow.right" : (change! > 0 ? "arrow.up.right" : "arrow.down.right")
        let tone = flat ? Palette.secondary : (row.good ? Palette.steps : Palette.protein)
        let spoken = change == nil ? "no trend yet" : flat ? "about the same" : change! > 0 ? "going up" : "going down"

        return HStack(spacing: 12) {
            Image(systemName: area.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(area.color)
                .frame(width: 34, height: 34)
                .background(Circle().fill(area.color.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(area.title).font(.system(size: 15, weight: .semibold))
                Text(row.value)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Sparkline(points: row.trend.points, minSpan: row.threshold * 3)
                .stroke(area.color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 70, height: 26)
            Image(systemName: arrow)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tone)
                .frame(width: 18)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.secondary.opacity(0.6))
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(area.title), \(row.value), \(spoken)")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: Patterns

/// What a good night goes with, each with two tiny bars.
struct PatternsCard: View {
    var patterns: [Insights.Pattern]

    var body: some View {
        Card {
            if patterns.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Still learning").font(.system(size: 15, weight: .semibold))
                    Text("Needs a few more good and short nights.")
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(patterns) { finding($0) }
                }
            }
        }
    }

    private func finding(_ p: Insights.Pattern) -> some View {
        let night = "\(Insights.formatHours(p.sleepThreshold))+"
        let difference = Int(abs(p.rested - p.short).rounded())
        let more = p.rested > p.short
        let title: String = switch p.metric {
        case .steps: "\(difference.formatted()) \(more ? "more" : "fewer") steps after good nights"
        case .calories: "\(difference.formatted()) kcal \(more ? "more" : "less") after good nights"
        case .recovery: "Recovery \(difference) \(more ? "higher" : "lower") after good nights"
        }
        let color: Color = p.metric == .calories ? Palette.food : Palette.steps
        let most = max(p.rested, p.short, 1)

        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 14.5, weight: .semibold))
            bar(night, p.rested, of: most, color: color)
            bar("Less", p.short, of: most, color: color.opacity(0.4))
        }
        .accessibilityElement(children: .combine)
    }

    private func bar(_ label: String, _ value: Double, of most: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                .frame(width: 56, alignment: .leading)
            GeometryReader { geo in
                Capsule().fill(color).frame(width: max(geo.size.width * value / most, 6))
            }
            .frame(height: 7)
            Text(Int(value.rounded()).formatted())
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 48, alignment: .trailing)
        }
    }
}

// MARK: Work on this

struct FocusCard: View {
    var focus: Insights.Focus?

    private var icon: (symbol: String, color: Color) {
        guard let focus else { return ("hourglass", Palette.secondary) }
        switch focus.pillar {
        case .sleep: return ("moon.fill", Palette.sleep)
        case .walking: return ("figure.walk", Palette.steps)
        case .food: return ("fork.knife", Palette.food)
        case .workouts: return ("dumbbell.fill", Palette.steps)
        case nil: return ("checkmark", Palette.steps)
        }
    }

    var body: some View {
        let color = icon.color
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(color.opacity(0.14)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(focus?.title ?? "Still learning").font(.system(size: 17, weight: .bold))
                    Text(focus?.detail ?? "Log a few days to get one thing to work on.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Going well

enum GoingWell {
    /// The best thing about the last 7 days, leaving out the area being worked on; nil when nothing stands out.
    static func line(_ days: [DaySummary], goals: InsightGoals, skipping: Insights.Pillar?, today: Date = .now) -> String? {
        let sleep = Insights.sleep(days, goals: goals, today: today)
        let steps = Insights.steps(days, goals: goals, today: today)
        let food = Insights.food(days, goals: goals, today: today)

        var found: [(share: Double, text: String)] = []
        func add(_ met: Int, _ of: Int, _ text: String) {
            if of >= 3, met >= 3, met * 2 >= of { found.append((Double(met) / Double(of), text)) }
        }
        if skipping != .sleep {
            add(sleep.nightsOnGoal, sleep.nights, "Sleep goal reached \(sleep.nightsOnGoal) of \(sleep.nights) nights.")
        }
        if skipping != .walking {
            add(steps.daysOnGoal, steps.days, "Step goal reached \(steps.daysOnGoal) of \(steps.days) days.")
        }
        if skipping != .food {
            add(food.onTargetDays, food.completeDays, "Calories on plan \(food.onTargetDays) of \(food.completeDays) days.")
        }
        add(food.proteinDays, food.loggedDays, "Protein on target \(food.proteinDays) of \(food.loggedDays) days.")
        if let best = found.max(by: { $0.share < $1.share }) { return best.text }

        let streak = Insights.foodStreak(days, today: today)
        return streak >= 3 ? "Food logged \(streak) days in a row." : nil
    }
}

struct GoingWellCard: View {
    var line: String

    var body: some View {
        Card(padding: 16) {
            HStack(spacing: 12) {
                Image(systemName: "hand.thumbsup.fill").foregroundStyle(Palette.steps)
                Text(line).font(.system(size: 14.5, weight: .medium))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Long term

/// Slow trends, week by week over everything recorded: resting heart rate and sleep score.
struct LongTermCard: View {
    var days: [DaySummary]
    var bandPaired: Bool

    var body: some View {
        let resting = StatsData.weekly(days) { $0.restingHeartRate }
        let score = StatsData.weekly(days) { day in day.sleepScore.map { Double($0) } }
        Card {
            if resting.count >= 3 || score.count >= 3 {
                VStack(alignment: .leading, spacing: 16) {
                    if resting.count >= 3 {
                        row("Resting heart rate", resting, unit: " bpm", color: Palette.protein, lowerIsBetter: true)
                    }
                    if score.count >= 3 {
                        row("Sleep score", score, unit: "", color: Palette.sleep, lowerIsBetter: false)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(bandPaired ? "Still learning" : "Needs the band").font(.system(size: 15, weight: .semibold))
                    Text("Resting heart rate and sleep score over the weeks.")
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
            }
        }
    }

    /// The latest weeks (up to four) against the first ones.
    private func row(_ title: String, _ weeks: [(week: Date, value: Double)], unit: String, color: Color,
                     lowerIsBetter: Bool) -> some View {
        let span = min(4, max(weeks.count / 2, 1))
        func mean(_ slice: ArraySlice<(week: Date, value: Double)>) -> Double {
            slice.reduce(0) { $0 + $1.value } / Double(slice.count)
        }
        let now = mean(weeks.suffix(span))
        let change = Int((now - mean(weeks.prefix(span))).rounded())
        let since = weeks.first?.week.formatted(.dateTime.month(.abbreviated).day()) ?? ""
        let text = change == 0 ? "Steady since \(since)" : "\(change > 0 ? "Up" : "Down") \(abs(change))\(unit) since \(since)"
        let tone = change == 0 ? Palette.secondary : ((change < 0) == lowerIsBetter ? Palette.steps : Palette.protein)
        let points = weeks.enumerated().map { CGPoint(x: Double($0.offset) / Double(max(weeks.count - 1, 1)), y: $0.element.value) }

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                Text("\(Int(now.rounded()))\(unit)").font(.system(size: 22, weight: .bold, design: .rounded))
                Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(tone)
            }
            Spacer(minLength: 4)
            Sparkline(points: points, minSpan: 6)
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 130, height: 38)
        }
        .accessibilityElement(children: .combine)
    }
}
