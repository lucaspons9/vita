import Charts
import SwiftUI

struct StatsView: View {
    @Environment(AppState.self) private var state
    @State private var selectedDay: Date?
    @State private var sheetDay: SelectedDay?

    var body: some View {
        let days = state.daySummaries()
        let goals = state.insightGoals
        let today = Date.now
        let byDay = Dictionary(days.map { (Calendar.current.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { $1 })
        let hasData = days.contains { $0.score != nil }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Stats").font(.system(size: 34, weight: .bold)).padding(.top, 12)

                    if hasData, let focus = Insights.focus(days, goals: goals, today: today) { FocusCard(focus: focus) }

                    MonthCalendarView(selection: $selectedDay,
                                      scoreFor: { byDay[Calendar.current.startOfDay(for: $0)]?.score?.total },
                                      earliest: days.first { $0.score != nil }?.date ?? today,
                                      onSelectDay: { sheetDay = SelectedDay(date: $0) })

                    if hasData {
                        SleepCard(stats: Insights.sleep(days, goals: goals, today: today))
                        WalkingCard(stats: Insights.steps(days, goals: goals, today: today)) { day in
                            selectedDay = day
                            sheetDay = SelectedDay(date: day)
                        }
                        WorkoutsCard(weeks: Insights.workoutWeeks(days, goal: goals.weeklyWorkoutMinutes, today: today))
                        FoodCard(stats: Insights.food(days, goals: goals, today: today),
                                 streak: Insights.foodStreak(days, today: today),
                                 top: Insights.topFoods(state.loggedMeals, today: today))
                        let patterns = Insights.sleepPatterns(days, goals: goals, today: today)
                        if !patterns.isEmpty { PatternsCard(lines: patterns) }
                        if let bw = Insights.bestAndWorst(days, goals: goals, today: today) {
                            BestWorstCard(best: bw.best, worst: bw.worst) { day in
                                selectedDay = day
                                sheetDay = SelectedDay(date: day)
                            }
                        }
                        NavigationLink { TrendsView() } label: { TrendsRow() }
                            .buttonStyle(PressableStyle())
                            .accessibilityIdentifier("trendsRow")
                        Color.clear.frame(height: 90)
                    } else {
                        EmptyInsightsCard()
                    }
                }
                .padding(.horizontal, 20)
                .foregroundStyle(Palette.ink)
            }
            .background(Color.white)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $sheetDay) { DayDetailView(day: $0.date) }
            .sensoryFeedback(.selection, trigger: sheetDay?.date) { _, new in new != nil }
        }
    }
}

private struct SelectedDay: Identifiable {
    var date: Date
    var id: Date { date }
}

// MARK: Cards

private struct CardTitle: View {
    var title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 17, weight: .bold))
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 13)).foregroundStyle(Palette.secondary) }
        }
    }
}

/// The one thing to work on this week.
private struct FocusCard: View {
    var focus: Insights.Focus

    private var style: (symbol: String, color: Color) {
        switch focus.pillar {
        case .sleep: ("moon.fill", Palette.sleep)
        case .walking: ("figure.walk", Palette.steps)
        case .food: ("fork.knife", Palette.food)
        case .workouts: ("dumbbell.fill", Palette.steps)
        case nil: ("checkmark", Palette.steps)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: style.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(style.color)
                .frame(width: 40, height: 40)
                .background(Circle().fill(style.color.opacity(0.14)))
            VStack(alignment: .leading, spacing: 4) {
                Text(focus.pillar == nil ? "This week" : "Focus this week")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.secondary)
                Text(focus.title).font(.system(size: 18, weight: .bold))
                Text(focus.detail).font(.system(size: 14)).foregroundStyle(Palette.ink.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(style.color.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(style.color.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Section header with the pillar's colour and symbol.
private struct PillarTitle: View {
    var title: String
    var symbol: String
    var color: Color
    var trailing: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Label(title, systemImage: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
            Spacer()
            Text(trailing).font(.system(size: 13)).foregroundStyle(Palette.secondary)
        }
    }
}

/// Big number, caption, and an optional change vs the week before.
private struct Headline: View {
    var value: String
    var caption: String
    var change: (text: String, up: Bool)? = nil
    /// Whether going up is good; nil colours the change neutrally.
    var upIsGood: Bool? = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 28, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(caption).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            if let change {
                let color = upIsGood.map { $0 == change.up ? Palette.steps : Palette.protein } ?? Palette.secondary
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: change.up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 9))
                    Text(change.text).font(.system(size: 12.5))
                }
                .foregroundStyle(color)
                .padding(.top, 2)
            }
        }
    }
}

/// "5 of 7" with seven small dots, filled for each day on goal.
private struct DaysOnGoal: View {
    var hit: Int
    var of: Int
    var label: String
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<max(of, 1), id: \.self) { i in
                    Capsule().fill(i < hit ? color : Palette.track).frame(height: 6)
                }
            }
            Text("\(hit) of \(of) \(label)").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SleepCard: View {
    var stats: Insights.SleepStats

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                PillarTitle(title: "Sleep", symbol: "moon.fill", color: Palette.sleep, trailing: "Last 7 nights")
                if let avg = stats.average {
                    HStack(alignment: .top, spacing: 16) {
                        Headline(value: Insights.formatHours(avg), caption: "Average a night",
                                 change: Insights.change(avg, stats.previousAverage, threshold: 5.0 / 60) {
                                     Insights.formatDuration(minutes: Int(($0 * 60 / 5).rounded()) * 5)
                                 })
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Headline(value: stats.debtHours < 0.25 ? "None" : Insights.formatHours(stats.debtHours),
                                 caption: "Short of \(Insights.formatHours(stats.goal)) goal")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    DaysOnGoal(hit: stats.nightsOnGoal, of: stats.nights,
                               label: stats.nights == 1 ? "night on goal" : "nights on goal", color: Palette.sleep)
                } else {
                    Empty(text: "No sleep recorded this week. Wear your Watch to bed or log it on Home.")
                }
            }
        }
    }
}

private struct WalkingCard: View {
    var stats: Insights.StepStats
    var onTapBest: (Date) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                PillarTitle(title: "Walking", symbol: "figure.walk", color: Palette.steps, trailing: "Last 7 days")
                if let avg = stats.average {
                    Headline(value: avg.formatted(), caption: "Steps a day · goal \(stats.goal.formatted())",
                             change: Insights.change(Double(avg), stats.previousAverage.map { Double($0) }, threshold: 250) {
                                 "\((Int(($0 / 100).rounded()) * 100).formatted()) steps"
                             })
                    DaysOnGoal(hit: stats.daysOnGoal, of: stats.days,
                               label: stats.days == 1 ? "day on goal" : "days on goal", color: Palette.steps)
                    if let best = stats.best, stats.days >= 2 {
                        Button { onTapBest(best.date) } label: {
                            HStack {
                                Text("Best: \(best.date.formatted(.dateTime.weekday(.wide))), \(best.steps.formatted()) steps")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(Palette.secondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                    }
                } else {
                    Empty(text: "No steps yet. Connect Apple Health in You to see your walking.")
                }
            }
        }
    }
}

private struct WorkoutsCard: View {
    var weeks: Insights.WorkoutWeeks

    var body: some View {
        let progress = weeks.goal > 0 ? min(Double(weeks.thisWeekMinutes) / Double(weeks.goal), 1) : 0
        Card {
            VStack(alignment: .leading, spacing: 14) {
                PillarTitle(title: "Workouts", symbol: "dumbbell.fill", color: Palette.steps, trailing: "This week")
                HStack(alignment: .center, spacing: 16) {
                    ZStack {
                        RingView(progress: progress, color: Palette.steps, lineWidth: 7)
                        Text("\(Int((progress * 100).rounded()))%").font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Insights.formatDuration(minutes: weeks.thisWeekMinutes)) of \(Insights.formatDuration(minutes: weeks.goal))")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        Text(weeks.streak > 0
                             ? "Goal hit \(weeks.streak) \(weeks.streak == 1 ? "week" : "weeks") in a row"
                             : "Last week: \(Insights.formatDuration(minutes: weeks.lastWeekMinutes))")
                            .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

private struct Empty: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 14)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct PatternsCard: View {
    var lines: [String]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "How sleep shapes your day", trailing: "30 days")
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "moon.zzz.fill").font(.system(size: 12)).foregroundStyle(Palette.sleep)
                        Text(line).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

private struct BestWorstCard: View {
    var best: Insights.DayHighlight
    var worst: Insights.DayHighlight
    var onTap: (Date) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "This month")
                row(label: "Best day", best)
                Divider().overlay(Palette.stroke)
                row(label: "Worst day", worst)
            }
        }
    }

    private func row(label: String, _ h: Insights.DayHighlight) -> some View {
        let score = h.day.score?.total ?? 0
        return Button { onTap(h.day.date) } label: {
            HStack(spacing: 12) {
                Text("\(score)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(ScoreBand.color(for: score))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(ScoreBand.color(for: score).opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(label) · \(h.day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                        .font(.system(size: 15, weight: .semibold))
                    Text(h.reason).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
            }
            .foregroundStyle(Palette.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

private struct FoodCard: View {
    var stats: Insights.FoodStats
    var streak: Int
    var top: [Insights.FoodCount]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                PillarTitle(title: "Food", symbol: "fork.knife", color: Palette.food, trailing: "Last 7 days")
                if stats.loggedDays == 0 {
                    Empty(text: "No meals logged in the last 7 days. Say what you ate with the + button.")
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        Headline(value: stats.averageCalories.map { "\($0.formatted())" } ?? "–",
                                 caption: "kcal a day · goal \(stats.calorieGoal.formatted())")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Headline(value: "\(stats.loggedDays)/7", caption: streak > 1 ? "Days logged · \(streak) in a row" : "Days logged")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if stats.completeDays > 0 {
                        DaysOnGoal(hit: stats.onTargetDays, of: stats.completeDays,
                                   label: "full days within 10% of your calories", color: Palette.food)
                    }
                    DaysOnGoal(hit: stats.proteinDays, of: stats.loggedDays,
                               label: "days reaching ~\(stats.proteinGoal) g protein", color: Palette.protein)
                    if stats.completeDays < stats.loggedDays {
                        Text("Calories only count days with 2+ meals logged, so a quick breakfast log doesn't look like under-eating.")
                            .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !top.isEmpty {
                    Divider().overlay(Palette.stroke)
                    Text("Most logged · 30 days").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
                    ForEach(Array(top.enumerated()), id: \.offset) { i, food in
                        HStack {
                            Text("\(i + 1)").font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(Palette.food).frame(width: 16, alignment: .leading)
                            Text(food.name).font(.system(size: 15, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text("×\(food.count)").font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(Palette.secondary)
                        }
                    }
                }
            }
        }
    }
}

private struct TrendsRow: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "chart.bar.fill")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Palette.card))
            VStack(alignment: .leading, spacing: 2) {
                Text("Trends").font(.system(size: 16, weight: .semibold))
                Text("Score, sleep, steps, workouts and calories charts")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
        }
        .foregroundStyle(Palette.ink)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.stroke, lineWidth: 1))
    }
}

private struct EmptyInsightsCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.card))
            Text("Your insights start here").font(.system(size: 17, weight: .bold))
            Text("Log meals, sleep and workouts for a few days. Each day gets a coloured dot above, and here you'll see how your week compares, your streaks and your best days.")
                .font(.system(size: 14)).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                legend(Palette.steps, "80+")
                legend(Palette.carbs, "60–79")
                legend(Palette.protein, "Under 60")
            }
            .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.card))
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.secondary)
        }
    }
}

// MARK: Trends

private struct TrendsView: View {
    @Environment(AppState.self) private var state
    @State private var days = 7

    var body: some View {
        let plan = state.plan
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SegmentedToggle(options: [(7, "Week"), (30, "Month")], selection: $days)

                ChartCard(title: "Vita Score", symbol: "sparkles", color: Palette.ink,
                          data: state.scoreHistory(days: days), goal: 80, days: days,
                          format: { "\(Int($0.rounded()))" }, todayIsPartial: true)
                ChartCard(title: "Sleep", symbol: "moon.fill", color: Palette.sleep,
                          data: Array(state.sleepHistory.suffix(days)), goal: plan.sleepHours, days: days,
                          format: { Coach.formatHours($0) }, onGoal: { $0 >= plan.sleepHours - 0.25 })
                ChartCard(title: "Steps", symbol: "figure.walk", color: Palette.steps,
                          data: Array(state.stepsHistory.suffix(days)), goal: Double(plan.steps), days: days,
                          format: { Int($0).formatted() }, todayIsPartial: true)
                ChartCard(title: "Workouts", symbol: "dumbbell.fill", color: Palette.steps,
                          data: state.workoutHistory(days: days), goal: nil, days: days,
                          format: { Insights.formatDuration(minutes: Int($0)) }, zeroCounts: true,
                          headline: .total(goal: plan.weeklyActiveMinutes * days / 7))
                ChartCard(title: "Calories", symbol: "flame.fill", color: Palette.food,
                          data: state.caloriesHistory(days: days), goal: Double(plan.calories), days: days,
                          format: { "\(Int($0).formatted()) kcal" }, todayIsPartial: true,
                          onGoal: { abs($0 / Double(max(plan.calories, 1)) - 1) <= 0.1 })
                Color.clear.frame(height: 90)
            }
            .padding(.horizontal, 20)
            .foregroundStyle(Palette.ink)
        }
        .background(Color.white)
        .navigationTitle("Trends")
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.visible, for: .navigationBar)
    }
}
private struct ChartCard: View {
    enum HeadlineKind { case average, total(goal: Int) }

    var title: String
    var symbol: String
    var color: Color
    var data: [DayStat]
    /// Daily goal drawn as a dashed line; nil for weekly goals like workouts.
    var goal: Double?
    var days: Int
    var format: (Double) -> String
    /// Days at zero are real data (rest days), not missing data.
    var zeroCounts = false
    /// Today isn't over (steps, calories, score), so it's left out of the average and the goal count.
    var todayIsPartial = false
    /// Whether a day's value is on goal; defaults to reaching 95% of the goal.
    var onGoal: ((Double) -> Bool)? = nil
    var headline: HeadlineKind = .average

    // Weekly ticks, skipping any too close to the trailing edge where the label would be truncated.
    private var weeklyTicks: [Date] {
        data.enumerated().filter { $0.offset % 7 == 0 && $0.offset <= data.count - 5 }.map(\.element.date)
    }

    private func isOnGoal(_ v: Double) -> Bool {
        guard let goal else { return v > 0 }
        return onGoal?(v) ?? (v >= goal * 0.95)
    }

    var body: some View {
        let cal = Calendar.current
        let firstData = data.first { $0.value > 0 }?.date
        // Days with a value (rest days count as zero for workouts, but only from the first recorded day).
        let filled = data.filter { d in
            if todayIsPartial && cal.isDateInToday(d.date) { return false }
            if d.value > 0 { return true }
            return zeroCounts && !cal.isDateInToday(d.date) && firstData.map { d.date >= $0 } == true
        }
        let avg = filled.isEmpty ? 0 : filled.map(\.value).reduce(0, +) / Double(filled.count)
        let total = data.map(\.value).reduce(0, +)
        let hit = filled.filter { isOnGoal($0.value) }.count

        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(title, systemImage: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(color)
                    Spacer()
                    switch headline {
                    case .average:
                        Text(filled.isEmpty ? "" : "\(hit) of \(filled.count) days on goal")
                            .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    case .total:
                        Text("\(data.filter { $0.value > 0 }.count) active days")
                            .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    switch headline {
                    case .average:
                        Text(filled.isEmpty ? "No data yet" : format(avg))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text(todayIsPartial ? "Daily average, today not included" : "Daily average")
                            .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    case .total(let goal):
                        Text(format(total)).font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Total · goal \(format(Double(goal)))").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    }
                }
                Chart {
                    ForEach(data) { d in
                        BarMark(x: .value("Day", d.date, unit: .day), y: .value(title, d.value))
                            .foregroundStyle(isOnGoal(d.value) ? color : color.opacity(0.35))
                            .cornerRadius(days == 7 ? 6 : 2)
                    }
                    if let goal {
                        RuleMark(y: .value("Goal", goal))
                            .foregroundStyle(Palette.secondary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                .chartXAxis {
                    if days == 7 {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                        }
                    } else {
                        AxisMarks(values: weeklyTicks) { _ in
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { _ in
                        AxisGridLine().foregroundStyle(Palette.track)
                        AxisValueLabel()
                    }
                }
                .frame(height: 150)
                .animation(.smooth, value: days)
            }
        }
    }
}
