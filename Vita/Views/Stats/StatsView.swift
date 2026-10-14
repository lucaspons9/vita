import Charts
import SwiftUI

struct StatsView: View {
    @Environment(AppState.self) private var state
    @State private var days = 7

    var body: some View {
        let plan = state.plan
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Stats").font(.system(size: 34, weight: .bold)).padding(.top, 12)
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
                    Color.clear.frame(height: 20)
                }
                .padding(.horizontal, 20)
                .foregroundStyle(Palette.ink)
            }
            .background(Color.white)
            .toolbar(.hidden, for: .navigationBar)
        }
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
