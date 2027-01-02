import SwiftUI

/// Today's heart rate. Only shown with the band.
struct BodyCard: View {
    @Environment(AppState.self) private var state
    var day: Date

    var body: some View {
        HomeCardView(title: "Body") {
            BodyDetailView(day: day)
        } content: {
            caption("Heart rate")
            DayHeartChart(band: state.band, day: day, workouts: state.workouts(on: day), scrubs: true, floatingReadout: true)
                .frame(height: 140)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Palette.secondary)
            .padding(.bottom, -6)
    }
}

/// Last night's time and stages with its quality. Without the band (or once edited) just the hours.
struct SleepCard: View {
    @Environment(AppState.self) private var state
    var day: Date

    var body: some View {
        let night = state.bandPaired && state.sleepLog(for: day) == nil ? state.band.night(endingOn: day) : nil
        let score = state.sleepScore(on: day)
        let source = state.sleepSource(for: day)
        let hours = night?.asleepHours ?? state.sleepHours(for: day)
        HomeCardView(title: "Sleep", note: source == .saved ? "Adjusted" : source == .assumed && night == nil && hours > 0 ? "Your usual" : "") {
            SleepDetailView(day: day)
        } content: {
            HStack {
                HomeValue(value: hours > 0 ? Coach.formatHours(hours) : "–", goal: "goal \(Coach.formatHours(state.plan.sleepHours))")
                Spacer(minLength: 8)
                if let score { QualityDial(score: score.total) }
            }
            if let night { NightChart(night: night) }
        }
    }
}

/// Sleep quality: a small ring next to the hours.
struct QualityDial: View {
    var score: Int

    var body: some View {
        HStack(spacing: 8) {
            Text("Quality").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            ZStack {
                RingView(progress: Double(score) / 100, color: Palette.sleep, lineWidth: 5)
                Text("\(score)")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .frame(width: 46, height: 46)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep quality \(score) out of 100")
    }
}

/// Steps, hour by hour.
struct ActivityCard: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onWorkout: () -> Void

    var body: some View {
        let activity = state.activity(on: day)
        let steps = activity.steps
        let minutes = state.workoutMinutes(on: day)
        HomeCardView(title: "Activity", note: minutes > 0 ? "\(minutes) min workout" : "") {
            ActivityDetailView(day: day)
        } content: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HomeValue(value: steps.map { $0.formatted() } ?? "–", goal: "of \(state.plan.stepGoal.formatted()) steps")
                Spacer(minLength: 0)
                if let kcal = activity.activeCalories {
                    Text("\(kcal.formatted()) kcal burned")
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.food)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                HourlySteps(day: day)
                addButton
            }
        }
    }

    /// Your usual activities are one tap away; without any, "+" opens the log.
    @ViewBuilder private var addButton: some View {
        let presets = Array(state.activityPresets.prefix(2))
        if presets.isEmpty {
            Button(action: onWorkout) { PlusIcon(color: Palette.steps) }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Add workout")
        } else {
            Menu {
                ForEach(presets) { preset in
                    Button {
                        state.togglePreset(preset, on: day)
                    } label: {
                        Label(preset.title, systemImage: state.presetDone(preset, on: day) ? "checkmark" : preset.kind.symbol)
                    }
                }
                Button(action: onWorkout) { Label("Other workout", systemImage: "plus") }
            } label: {
                PlusIcon(color: Palette.steps)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Add workout")
        }
    }
}

/// The day's steps chart, loading its hours.
struct HourlySteps: View {
    @Environment(AppState.self) private var state
    var day: Date

    private struct Request: Equatable {
        var day: Date
        var steps: Int
        var syncs: Int
    }

    var body: some View {
        StepsChart(day: day, hours: state.hourlySteps[Calendar.current.startOfDay(for: day)] ?? [],
                   workouts: state.workouts(on: day))
            // Again whenever the day's total moves or the band is read.
            .task(id: Request(day: day, steps: state.activity(on: day).steps ?? 0, syncs: state.bandUpdates)) {
                await state.loadHourlySteps(for: day)
            }
    }
}

/// Calories and protein against their goals, your focus first and bigger.
struct FoodCard: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onVoice: () -> Void

    var body: some View {
        let meals = state.meals(on: day)
        let plan = state.plan
        let focus = state.profile.foodFocus
        let left = focus.goal(in: plan) - focus.value(of: meals)
        let word = left < 0 ? "over" : Calendar.current.isDateInToday(day) ? "left" : "under"
        HomeCardView(title: "Food", note: meals.isEmpty ? "Nothing logged" : "") {
            FoodDetailView(day: day)
        } content: {
            HomeValue(value: abs(left).formatted(), goal: "\(focus.longUnit) \(word)")
            HStack(alignment: .bottom, spacing: 8) {
                VStack(spacing: 10) {
                    bar(focus, meals, plan, height: 18)
                    bar(focus.other, meals, plan, height: 8)
                }
                // Logs to the day shown. Without AI features the sheet offers them and lets you type instead.
                Button(action: onVoice) { PlusIcon(color: Palette.food) }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Add food")
                    .accessibilityIdentifier("log-food")
            }
        }
    }

    private func bar(_ kind: FoodFocus, _ meals: [Meal], _ plan: Plan, height: CGFloat) -> some View {
        GoalBar(name: kind.title, value: kind.value(of: meals), goal: kind.goal(in: plan), unit: kind.unit,
                color: kind.color, height: height)
    }
}
