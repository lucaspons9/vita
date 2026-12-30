import SwiftUI

/// Steps and calories burned, the day by the hour, the last week and the day's workouts.
struct ActivityDetailView: View {
    var day: Date = .now
    @Environment(AppState.self) private var state
    @State private var logging = false
    @State private var deletions = 0
    @State private var measure = Measure.steps

    private enum Measure: String, CaseIterable, Identifiable {
        case steps = "Steps", calories = "Calories"

        var id: String { rawValue }
    }

    var body: some View {
        let activity = state.activity(on: day)
        let workouts = state.workouts(on: day)
        let goal = state.plan.stepGoal
        DetailScreen(title: "Activity", day: day) {
            DetailCard {
                HomeValue(value: activity.steps.map { $0.formatted() } ?? "–", goal: "of \(goal.formatted()) steps")
                HourlySteps(day: day)
                if let kcal = activity.activeCalories {
                    HomeValue(value: kcal.formatted(), goal: "kcal burned")
                        .padding(.top, 8)
                    StepsChart(day: day, hours: hourly { $0.kcal }, workouts: [], color: Palette.food, unit: "calories",
                               floor: 12, stepHours: hourly { Double($0.steps) })
                }
                if let source = activity.source {
                    Text("From \(source.label)").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
            }
            DetailCard(title: "Last 7 days") {
                Picker("Measure", selection: $measure) {
                    ForEach(Measure.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                week
            }
            DetailCard(title: "Workouts") {
                if workouts.isEmpty {
                    Text("None logged").font(.system(size: 15)).foregroundStyle(Palette.secondary)
                }
                ForEach(workouts) { row($0) }
                CardButton(text: "Log workout", symbol: "plus", color: Palette.steps) { logging = true }
            }
        }
        .sheet(isPresented: $logging) { WorkoutLogSheet(day: day) }
        .sensoryFeedback(.warning, trigger: deletions)
    }

    /// The band's 15-minute slots of the day added up by the hour.
    private func hourly(_ value: (BandActivity) -> Double) -> [DayStat] {
        let cal = Calendar.current
        return Dictionary(grouping: state.band.activitySlots(on: day)) { cal.dateInterval(of: .hour, for: $0.date)?.start ?? $0.date }
            .map { DayStat(date: $0.key, value: $0.value.reduce(0) { $0 + value($1) }) }
            .sorted { $0.date < $1.date }
    }

    private var week: some View {
        let cal = Calendar.current
        let end = cal.startOfDay(for: day)
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: end) }
        let steps = Dictionary(state.stepHistory.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        // Calories only come from the band, so days without it stay empty.
        let points = days.compactMap { date in
            let value = switch measure {
            case .steps: steps[date]
            case .calories: state.activity(on: date).activeCalories.map(Double.init)
            }
            return value.flatMap { $0 > 0 ? DayStat(date: date, value: $0) : nil }
        }
        return WeekTrend(days: days, points: points)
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
