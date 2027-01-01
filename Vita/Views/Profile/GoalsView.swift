import SwiftUI

/// You → Goals (Stats opens it too): a slider for each goal. Protein, carbs and fat follow the calories.
struct GoalsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        Form {
            Section {
                Picker("Food goal you follow", selection: $state.profile.foodFocus) {
                    ForEach(FoodFocus.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Shown first on Home and on the Food page.")
            }
            ForEach(GoalKind.allCases) { kind in
                Section {
                    GoalSlider(kind: kind, offersRecommended: true)
                        // A busy week caps workouts, so there's nothing to set until it's over.
                        .disabled(kind == .workouts && state.focusSleep)
                } header: {
                    Text(kind.title)
                }
            }
            if state.focusSleep {
                Section {
                } footer: {
                    Text("Busy week is on, so recommended walking and workouts are lower and sleep is longer. Switch it off from Home.")
                }
            }
        }
        .navigationTitle("Goals")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: state.profile) { _, _ in state.refreshNudges() }
    }
}

/// The goals you can set yourself.
enum GoalKind: CaseIterable, Identifiable {
    case calories, steps, sleep, workouts

    var id: Self { self }

    var title: String {
        switch self {
        case .calories: "Calories"
        case .steps: "Steps"
        case .sleep: "Sleep"
        case .workouts: "Workouts"
        }
    }

    var symbol: String {
        switch self {
        case .calories: "fork.knife"
        case .steps: "figure.walk"
        case .sleep: "moon.fill"
        case .workouts: "figure.run"
        }
    }

    var color: Color {
        switch self {
        case .calories: Palette.food
        case .steps, .workouts: Palette.steps
        case .sleep: Palette.sleep
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .calories: Double(Plan.calorieGoalRange.lowerBound)...Double(Plan.calorieGoalRange.upperBound)
        case .steps: Double(Plan.stepGoalRange.lowerBound)...Double(Plan.stepGoalRange.upperBound)
        case .sleep: Plan.sleepGoalRange
        case .workouts: Double(Plan.weeklyActiveGoalRange.lowerBound)...Double(Plan.weeklyActiveGoalRange.upperBound)
        }
    }

    var step: Double {
        switch self {
        case .calories: Double(Plan.calorieGoalStep)
        case .steps: Double(Plan.stepGoalStep)
        case .sleep: Plan.sleepGoalStep
        case .workouts: Double(Plan.weeklyActiveGoalStep)
        }
    }

    /// The nearest step inside the range.
    func snap(_ value: Double) -> Double {
        clamp((value / step).rounded() * step)
    }

    func clamp(_ value: Double) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    func value(in plan: Plan) -> Double {
        switch self {
        case .calories: Double(plan.calories)
        case .steps: Double(plan.stepGoal)
        case .sleep: plan.sleepHours
        case .workouts: Double(plan.weeklyActiveMinutes)
        }
    }

    func isCustom(_ profile: UserProfile) -> Bool {
        switch self {
        case .calories: profile.calorieGoal != nil
        case .steps: profile.stepGoal != nil
        case .sleep: profile.sleepGoal != nil
        case .workouts: profile.weeklyActiveGoal != nil
        }
    }

    /// Your own goal; nil goes back to the recommended one.
    func set(_ value: Double?, in profile: inout UserProfile) {
        switch self {
        case .calories: profile.calorieGoal = value.map { Int($0) }
        case .steps: profile.stepGoal = value.map { Int($0) }
        case .sleep: profile.sleepGoal = value
        case .workouts: profile.weeklyActiveGoal = value.map { Int($0) }
        }
    }

    func label(_ value: Double) -> String {
        switch self {
        case .calories: "\(Int(value).formatted()) kcal"
        case .steps: "\(Int(value).formatted()) steps"
        case .sleep: Coach.formatHours(value)
        case .workouts: "\(Int(value)) min"
        }
    }

    var period: String {
        switch self {
        case .calories, .steps: "a day"
        case .sleep: "a night"
        case .workouts: "a week"
        }
    }

    /// What goes with the goal: macros, minutes of walking, bedtime.
    func caption(_ profile: UserProfile, plan: Plan) -> String {
        switch self {
        case .calories:
            "\(plan.protein)g protein · \(plan.carbs)g carbs · \(plan.fat)g fat"
        case .steps:
            "About \(plan.stepGoal / 100) minutes of walking"
        case .sleep:
            "Bed at \(Coach.bedtime(for: profile, plan: plan).clockString), up at \(profile.wakeMinutes.clockString)"
        case .workouts:
            "Any sport counts"
        }
    }
}

/// One goal: its value and a smooth slider. Nothing is saved until you move it.
struct GoalSlider: View {
    @Environment(AppState.self) private var state
    var kind: GoalKind
    /// Show whether it's the recommended value, with a way back to it.
    var offersRecommended = false
    /// Where the thumb is while you move it; saved on release, to the nearest step.
    @State private var drag: Double?
    @State private var editing = false

    var body: some View {
        let current = kind.value(in: state.plan)
        let shown = drag.map(kind.snap) ?? current
        let profile = preview
        let plan = drag == nil ? state.plan : Plan.make(for: profile, focusSleep: state.focusSleep)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(kind.color)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(kind.color.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(kind.label(shown))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Palette.ink)
                        Text(kind.period)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.secondary)
                    }
                    Text(kind.caption(profile, plan: plan))
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
            }
            Slider(value: Binding(
                get: { drag ?? kind.clamp(current) },
                set: { value in
                    guard value != (drag ?? kind.clamp(current)) else { return }
                    drag = value
                    // VoiceOver adjusts without a drag, so there's no release to wait for.
                    if !editing { commit() }
                }),
                   in: kind.range,
                   onEditingChanged: { isEditing in
                       editing = isEditing
                       if !isEditing { commit() }
                   })
            .tint(kind.color)
            .accessibilityLabel(kind.title)
            .accessibilityValue("\(kind.label(shown)) \(kind.period)")
            .accessibilityIdentifier("goal-\(kind.title.lowercased())")
            if offersRecommended { recommendation(current) }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: shown)
    }

    /// The profile as it would be with the slider where it is now.
    private var preview: UserProfile {
        var profile = state.profile
        if let drag { kind.set(kind.snap(drag), in: &profile) }
        return profile
    }

    @ViewBuilder
    private func recommendation(_ current: Double) -> some View {
        let recommended = kind.value(in: Plan.recommended(for: state.profile, focusSleep: state.focusSleep))
        if kind.isCustom(state.profile) && recommended != current {
            Button("Use recommended: \(kind.label(recommended))") {
                var profile = state.profile
                kind.set(nil, in: &profile)
                withAnimation(.snappy) { state.profile = profile }
            }
            .font(.system(size: 14, weight: .medium))
            // Borderless, or a tap anywhere in the row would press it.
            .buttonStyle(.borderless)
        } else {
            Text("Recommended for you")
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
        }
    }

    private func commit() {
        guard let drag else { return }
        let value = kind.snap(drag)
        var profile = state.profile
        if value != kind.value(in: state.plan) { kind.set(value, in: &profile) }
        withAnimation(.snappy) {
            state.profile = profile
            self.drag = nil
        }
    }
}
