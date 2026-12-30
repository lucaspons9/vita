import Charts
import SwiftUI

/// Steps and calories burned, the day by the hour, the last week and the day's workouts.
struct ActivityDetailView: View {
    var day: Date = .now
    @Environment(AppState.self) private var state
    @State private var logging = false
    @State private var deletions = 0

    var body: some View {
        let activity = state.activity(on: day)
        let workouts = state.workouts(on: day)
        let goal = state.plan.stepGoal
        DetailScreen(title: "Activity", day: day) {
            DetailCard {
                HomeValue(value: activity.steps.map { $0.formatted() } ?? "–", goal: "of \(goal.formatted()) steps")
                if let kcal = activity.activeCalories {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(kcal.formatted()) kcal").font(.system(size: 20, weight: .bold)).monospacedDigit()
                        Text("burned (estimate)").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                HourlySteps(day: day)
                if let source = activity.source {
                    Text("From \(source.label)").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
            }
            DetailCard(title: "Last 7 days") { week(goal: goal) }
            DetailCard(title: "Workouts") {
                if workouts.isEmpty {
                    Text("None logged").font(.system(size: 15)).foregroundStyle(Palette.secondary)
                }
                ForEach(workouts) { row($0) }
                CardButton(text: "Log workout", symbol: "plus", color: Palette.steps) { logging = true }
            }
        }
        .sheet(isPresented: $logging) { WorkoutLogSheet(day: day).workoutSheetStyle() }
        .sensoryFeedback(.warning, trigger: deletions)
    }

    private func week(goal: Int) -> some View {
        let cal = Calendar.current
        let end = cal.startOfDay(for: day)
        let byDay = Dictionary(state.stepHistory.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        let days: [DayStat] = (0..<7).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: end) else { return nil }
            return DayStat(date: date, value: byDay[date] ?? 0)
        }
        return Chart {
            ForEach(days) { stat in
                BarMark(x: .value("Day", stat.date, unit: .day), y: .value("Steps", stat.value), width: .ratio(0.55))
                    .cornerRadius(3)
                    .foregroundStyle(Palette.steps.opacity(stat.value >= Double(goal) ? 1 : 0.45))
            }
            RuleMark(y: .value("Goal", Double(goal)))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(Palette.secondary)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel().font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: 140)
    }

    private func row(_ workout: Workout) -> some View {
        HStack(spacing: 12) {
            Image(systemName: workout.kind.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.steps)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Palette.steps.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.kind.title).font(.system(size: 16, weight: .semibold))
                Text(workout.fromHealth ? "From Apple Health" : workout.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            Spacer()
            Text("\(workout.minutes) min").font(.system(size: 15, weight: .semibold))
            if !workout.fromHealth {
                Menu {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        state.deleteWorkout(workout)
                        deletions += 1
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(workout.kind.title)")
            }
        }
    }
}
