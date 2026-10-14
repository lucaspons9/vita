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

                    MonthCalendarView(selection: $selectedDay,
                                      scoreFor: { byDay[Calendar.current.startOfDay(for: $0)]?.score?.total },
                                      earliest: days.first { $0.score != nil }?.date ?? today,
                                      onSelectDay: { sheetDay = SelectedDay(date: $0) })

                    if hasData {
                        WeekCard(comparisons: Insights.weekComparison(days, goals: goals, today: today))
                        StreaksCard(foodStreak: Insights.foodStreak(days, today: today),
                                    weeks: Insights.workoutWeeks(days, goal: goals.weeklyWorkoutMinutes, today: today))
                        if let bw = Insights.bestAndWorst(days, goals: goals, today: today) {
                            BestWorstCard(best: bw.best, worst: bw.worst) { day in
                                selectedDay = day
                                sheetDay = SelectedDay(date: day)
                            }
                        }
                        FoodCard(top: Insights.topFoods(state.meals, today: today),
                                 protein: Insights.proteinDays(days, goal: goals.protein, today: today),
                                 proteinGoal: goals.protein)
                        NavigationLink { TrendsView() } label: { TrendsRow() }
                            .buttonStyle(PressableStyle())
                    } else {
                        EmptyInsightsCard()
                    }
                    // Room for the floating add button.
                    Color.clear.frame(height: 90)
                }
                .padding(.horizontal, 20)
                .foregroundStyle(Palette.ink)
            }
            .background(Color.white)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $sheetDay) { DaySummarySheet(day: $0.date) }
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

private struct WeekCard: View {
    var comparisons: [Insights.Comparison]

    var body: some View {
        let firstWeek = comparisons.allSatisfy { $0.previous == nil }
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "This week", trailing: firstWeek ? "Your first week" : "Last 7 days vs the 7 before")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), alignment: .top)],
                          alignment: .leading, spacing: 16) {
                    ForEach(comparisons, id: \.metric) { ComparisonTile(c: $0, showSentence: !firstWeek) }
                }
                if firstWeek {
                    Text("Averages count finished days. After a week you'll see how each one changed.")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct ComparisonTile: View {
    var c: Insights.Comparison
    var showSentence = true

    private var info: (title: String, symbol: String, color: Color) {
        switch c.metric {
        case .score: ("Vita Score", "sparkles", Palette.ink)
        case .sleep: ("Sleep", "moon.fill", Palette.sleep)
        case .workouts: ("Workouts", "figure.run", Palette.steps)
        case .calories: ("Calories", "flame.fill", Palette.food)
        }
    }

    var body: some View {
        let deltaColor = c.better.map { $0 ? Palette.steps : Palette.protein } ?? Palette.secondary
        VStack(alignment: .leading, spacing: 4) {
            Label(info.title, systemImage: info.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(info.color)
            Text(c.value).font(.system(size: 22, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
            if showSentence { HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let up = c.up {
                    Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(deltaColor)
                }
                Text(c.sentence)
                    .font(.system(size: 12.5))
                    .foregroundStyle(c.up == nil ? Palette.secondary : deltaColor)
                    .fixedSize(horizontal: false, vertical: true)
            } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct StreaksCard: View {
    var foodStreak: Int
    var weeks: Insights.WorkoutWeeks

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "Streaks")
                HStack(alignment: .top, spacing: 16) {
                    Streak(symbol: "fork.knife", color: Palette.food,
                           value: foodStreak == 1 ? "1 day" : "\(foodStreak) days",
                           detail: foodStreak > 0 ? "Food logged in a row" : "Log a meal to start a streak")
                    Streak(symbol: "figure.run", color: Palette.steps,
                           value: weeks.streak == 1 ? "1 week" : "\(weeks.streak) weeks",
                           detail: weeks.streak > 0
                               ? "Hit your \(weeks.goal) min workout goal"
                               : "Last week \(weeks.lastWeekMinutes) of \(weeks.goal) min")
                }
            }
        }
    }
}

private struct Streak: View {
    var symbol: String
    var color: Color
    var value: String
    var detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(Circle().fill(color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.system(size: 20, weight: .bold, design: .rounded))
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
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
    var top: [Insights.FoodCount]
    var protein: Insights.ProteinDays
    var proteinGoal: Int

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "Food", trailing: "Last 30 days")
                if top.isEmpty {
                    Text("No meals logged in the last 30 days").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Most logged").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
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
                if protein.logged > 0 {
                    Divider().overlay(Palette.stroke)
                    HStack(alignment: .firstTextBaseline) {
                        Label("Protein target", systemImage: "bolt.fill")
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.protein)
                        Spacer()
                        Text("\(protein.hit) of \(protein.logged) days")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    Text("Days you reached ~\(proteinGoal) g")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                        .padding(.top, -10)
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
                          format: { "\(Int($0.rounded()))" })
                ChartCard(title: "Sleep", symbol: "moon.fill", color: Palette.sleep,
                          data: Array(state.sleepHistory.suffix(days)), goal: plan.sleepHours, days: days,
                          format: { Coach.formatHours($0) })
                ChartCard(title: "Steps", symbol: "figure.walk", color: Palette.steps,
                          data: Array(state.stepsHistory.suffix(days)), goal: Double(plan.steps), days: days,
                          format: { Int($0).formatted() })
                ChartCard(title: "Workouts", symbol: "figure.run", color: Palette.steps,
                          data: state.workoutHistory(days: days), goal: Double(state.dailyWorkoutTarget), days: days,
                          format: { "\(Int($0)) min" }, zeroCounts: true)
                ChartCard(title: "Calories", symbol: "flame.fill", color: Palette.food,
                          data: state.caloriesHistory(days: days), goal: Double(plan.calories), days: days,
                          format: { "\(Int($0).formatted()) kcal" })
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
    var title: String
    var symbol: String
    var color: Color
    var data: [DayStat]
    var goal: Double
    var days: Int
    var format: (Double) -> String
    /// Days at zero are real data (rest days), not missing data.
    var zeroCounts = false

    // Weekly ticks, skipping any too close to the trailing edge where the label would be truncated.
    private var weeklyTicks: [Date] {
        data.enumerated().filter { $0.offset % 7 == 0 && $0.offset <= data.count - 5 }.map(\.element.date)
    }

    var body: some View {
        // Ignore empty days (e.g. today before logging) in the average, unless zero is a real value.
        let filled = data.filter { $0.value > 0 || (zeroCounts && !Calendar.current.isDateInToday($0.date)) }
        let avg = filled.isEmpty ? 0 : filled.map(\.value).reduce(0, +) / Double(filled.count)
        let hit = filled.filter { $0.value >= goal * 0.9 }.count

        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(title, systemImage: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(color)
                    Spacer()
                    Text("\(hit)/\(data.count) days on goal")
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(filled.isEmpty ? "No data yet" : format(avg))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Daily average").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                Chart {
                    ForEach(data) { d in
                        BarMark(x: .value("Day", d.date, unit: .day), y: .value(title, d.value))
                            .foregroundStyle(d.value >= goal * 0.9 ? color : color.opacity(0.35))
                            .cornerRadius(days == 7 ? 6 : 2)
                    }
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(Palette.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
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
