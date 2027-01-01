import SwiftUI

/// You → Goals (Stats opens it too): your stored goals, a bar for each. Nothing changes until you press Save.
struct GoalsView: View {
    @Environment(AppState.self) private var state
    /// Where you've moved the bars to, until saved.
    @State private var draft: [GoalKind: Double] = [:]

    var body: some View {
        List {
            Section {
                ForEach(GoalKind.allCases) { kind in
                    row(kind)
                        // A busy week caps workouts, so there's nothing to set until it's over.
                        .disabled(kind == .workouts && state.focusSleep)
                }
            } footer: {
                if state.focusSleep {
                    Text("Busy week is on, so recommended walking and workouts are lower and sleep is longer. Switch it off from Home.")
                }
            }
            if !changes.isEmpty {
                Section {
                    Button("Save", action: save)
                        .buttonStyle(PrimaryButtonStyle())
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("goals-save")
                }
            }
        }
        .animation(.snappy, value: changes.isEmpty)
        // It all fits on one screen, so it only scrolls if it has to (large text, small phones).
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("Goals")
        .navigationBarTitleDisplayMode(.large)
        .onChange(of: state.profile) { _, _ in state.refreshNudges() }
    }

    /// The goals moved away from what's stored, on their nearest step.
    private var changes: [GoalKind: Double] {
        var changes: [GoalKind: Double] = [:]
        for (kind, value) in draft where kind.snap(value) != kind.value(in: state.plan) {
            changes[kind] = kind.snap(value)
        }
        return changes
    }

    private func row(_ kind: GoalKind) -> some View {
        let current = kind.value(in: state.plan)
        let shown = draft[kind].map(kind.snap) ?? current
        return Label {
            VStack(spacing: 6) {
                LabeledContent(kind.title, value: "\(kind.shortLabel(shown)) \(kind.period)")
                    .monospacedDigit()
                Slider(value: Binding(
                    get: { draft[kind] ?? kind.clamp(current) },
                    set: { value in
                        guard value != (draft[kind] ?? kind.clamp(current)) else { return }
                        draft[kind] = value
                    }),
                       in: kind.range,
                       onEditingChanged: { editing in
                           // Let go: rest on the step that would be saved.
                           if !editing, let value = draft[kind] { draft[kind] = kind.snap(value) }
                       })
                .tint(Palette.ink)
                .accessibilityLabel(kind.title)
                .accessibilityValue("\(kind.label(shown)) \(kind.period)")
                .accessibilityIdentifier("goal-\(kind.title.lowercased())")
            }
        } icon: {
            Image(systemName: kind.outlineSymbol).foregroundStyle(Palette.ink)
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: shown)
    }

    private func save() {
        var profile = state.profile
        for (kind, value) in changes { kind.set(value, in: &profile) }
        withAnimation(.snappy) {
            state.profile = profile
            draft = [:]
        }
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

    var outlineSymbol: String {
        self == .sleep ? "moon" : symbol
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

    /// The label without "steps", which the row's title already says.
    func shortLabel(_ value: Double) -> String {
        self == .steps ? Int(value).formatted() : label(value)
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

/// One goal in onboarding: its value and a smooth slider. Nothing is saved until you move it.
struct GoalSlider: View {
    @Environment(AppState.self) private var state
    var kind: GoalKind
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
