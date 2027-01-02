import SwiftUI

/// You → Goals (Stats opens it too): your stored goals, a bar for each. Nothing changes until you press Save.
struct GoalsView: View {
    @Environment(AppState.self) private var state
    /// Where you've moved the bars to, until saved.
    @State private var draft: [GoalKind: Double] = [:]
    /// The Save button is showing its check.
    @State private var justSaved = false
    @State private var saves = 0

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
            // A choice of what to look at, not a goal, so it applies at once.
            Section {
                Picker("Food shows first", selection: Binding(get: { state.profile.foodFocus },
                                                              set: { state.profile.foodFocus = $0 })) {
                    ForEach(FoodFocus.allCases) { Text($0.title).tag($0) }
                }
                .tint(Palette.ink)
            }
        }
        // Room to scroll the last goal clear of the Save button, if it ever has to.
        .contentMargins(.bottom, showsSave ? 82 : 0, for: .scrollContent)
        .overlay(alignment: .bottom) {
            ZStack {
                if showsSave {
                    FloatingSaveButton(saved: justSaved, action: save)
                        .padding(.horizontal, 22)
                        .padding(.bottom, 12)
                        .transition(.scale(scale: 0.94).combined(with: .offset(y: 24)).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.45, bounce: 0.35), value: showsSave)
            .animation(.spring(duration: 0.35, bounce: 0.2), value: justSaved)
        }
        .toolbar {
            if !changes.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Undo") {
                        withAnimation(.snappy) { draft = [:] }
                    }
                }
            }
        }
        // The check stays a moment, then the button leaves.
        .task(id: justSaved) {
            guard justSaved else { return }
            try? await Task.sleep(for: .seconds(1.1))
            if !Task.isCancelled { justSaved = false }
        }
        .sensoryFeedback(.success, trigger: saves)
        // It all fits on one screen, so it only scrolls if it has to (large text, small phones).
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("Goals")
        .navigationBarTitleDisplayMode(.large)
        .onChange(of: state.profile) { _, _ in state.refreshNudges() }
    }

    private var showsSave: Bool { justSaved || !changes.isEmpty }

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
                LabeledContent {
                    value(kind, stored: current, shown: shown)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } label: {
                    Text(kind.title)
                }
                .monospacedDigit()
                Slider(value: Binding(
                    get: { draft[kind] ?? kind.clamp(current) },
                    set: { value in
                        guard value != (draft[kind] ?? kind.clamp(current)) else { return }
                        draft[kind] = value
                        justSaved = false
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

    /// The stored goal; once moved, it's crossed out next to the new one.
    private func value(_ kind: GoalKind, stored: Double, shown: Double) -> Text {
        guard shown != stored else { return Text("\(kind.shortLabel(stored)) \(kind.period)") }
        let old = Text(kind.crossedOutLabel(stored))
            .strikethrough()
            .font(.system(size: 15))
            .foregroundStyle(Palette.secondary.opacity(0.7))
        let new = Text(kind.shortLabel(shown))
            .fontWeight(.semibold)
            .foregroundStyle(Palette.ink)
        return Text("\(old)  \(new) \(kind.period)")
    }

    private func save() {
        var profile = state.profile
        for (kind, value) in changes { kind.set(value, in: &profile) }
        saves += 1
        justSaved = true
        withAnimation(.snappy) {
            state.profile = profile
            draft = [:]
        }
    }
}

/// Save, floating over the bottom of Goals. Once pressed it shrinks to a circle and draws a check.
private struct FloatingSaveButton: View {
    var saved: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text("Save")
                    .font(.system(size: 17, weight: .semibold))
                    .opacity(saved ? 0 : 1)
                Checkmark()
                    .trim(from: 0, to: saved ? 1 : 0)
                    .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .frame(width: 22, height: 16)
                    .opacity(saved ? 1 : 0)
                    .animation(.easeOut(duration: 0.4).delay(0.2), value: saved)
            }
            .foregroundStyle(Palette.onInk)
            .frame(maxWidth: saved ? 58 : .infinity)
            .frame(height: 58)
            .background(Capsule().fill(Palette.ink))
            .shadow(color: .black.opacity(0.15), radius: 15, y: 10)
        }
        .buttonStyle(PressableStyle())
        .allowsHitTesting(!saved)
        .accessibilityLabel(saved ? "Saved" : "Save")
        .accessibilityIdentifier("goals-save")
    }
}

private struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.32, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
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

    /// The old value when it's crossed out: the new one next to it already has the unit.
    func crossedOutLabel(_ value: Double) -> String {
        switch self {
        case .calories, .steps, .workouts: Int(value).formatted()
        case .sleep: label(value)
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
