import SwiftUI

struct TodayView: View {
    @Environment(AppState.self) private var state
    @State private var showVoiceLog = false
    @State private var showFocus = false
    @State private var voiceType: MealType?
    @State private var showSleepCheckIn = false
    @State private var showWorkoutLog = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if state.focusSleep { focusBanner }
                    ScoreCard()
                    CoachCard(suggestions: state.suggestions)
                    CaloriesCard()
                    HStack(spacing: 12) {
                        MetricTile(title: "Steps", value: state.stepsToday.formatted(),
                                   unit: "of \(state.plan.steps.formatted())",
                                   progress: Double(state.stepsToday) / Double(max(state.plan.steps, 1)),
                                   color: Palette.steps, symbol: "figure.walk")
                        Button { showSleepCheckIn = true } label: {
                            MetricTile(title: "Sleep", value: state.lastNightSleep > 0 ? Coach.formatHours(state.lastNightSleep) : "—",
                                       unit: "of \(Coach.formatHours(state.plan.sleepHours))",
                                       progress: state.lastNightSleep / state.plan.sleepHours,
                                       color: Palette.sleep, symbol: "moon.fill")
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityHint("Log last night's sleep")
                    }
                    WorkoutsCard { showWorkoutLog = true }
                    MealsSection()
                    Color.clear.frame(height: 90)
                }
                .padding(.horizontal, 20)
            }
            .background(Color.white)
            .refreshable { await state.refreshHealth() }
            .overlay(alignment: .bottomTrailing) { addButton }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showVoiceLog) { VoiceLogSheet(initialType: voiceType) }
            .onChange(of: state.pendingVoiceLog) { _, _ in openRequestedVoiceLog() }
            .onAppear { openRequestedVoiceLog(); openRequestedWorkoutLog() }
            .onChange(of: state.pendingWorkoutLog) { _, _ in openRequestedWorkoutLog() }
            .sheet(isPresented: $showWorkoutLog) { WorkoutLogSheet().presentationDetents([.fraction(0.85), .large]).presentationDragIndicator(.visible).presentationBackground(.white) }
            .sheet(isPresented: $showFocus) { FocusSheet().presentationDetents([.medium]) }
            .sheet(isPresented: $showSleepCheckIn, onDismiss: { state.markSleepPrompted() }) {
                SleepCheckInSheet().presentationDetents([.medium])
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await state.askForWorkoutAccessIfNeeded()
                await state.refreshHealth()
                if state.needsSleepCheckIn && !showVoiceLog && !showFocus { showSleepCheckIn = true }
            }
        }
    }

    private func openRequestedWorkoutLog() {
        guard state.pendingWorkoutLog else { return }
        state.pendingWorkoutLog = false
        showWorkoutLog = true
    }

    private func openRequestedVoiceLog() {
        guard let request = state.pendingVoiceLog else { return }
        state.pendingVoiceLog = nil
        voiceType = request.meal
        showVoiceLog = true
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                Text("Today").font(.system(size: 34, weight: .bold))
            }
            Spacer()
            Button { showFocus = true } label: {
                Label(state.focusSleep ? "Busy" : "Focus", systemImage: state.focusSleep ? "moon.fill" : "scope")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .foregroundStyle(state.focusSleep ? .white : Palette.ink)
                    .background(Capsule().fill(state.focusSleep ? Palette.sleep : Palette.card))
            }
            .buttonStyle(PressableStyle())
        }
        .foregroundStyle(Palette.ink)
        .padding(.top, 12)
    }

    private var focusBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.fill").foregroundStyle(Palette.sleep)
            VStack(alignment: .leading, spacing: 2) {
                Text("Busy period").font(.system(size: 15, weight: .semibold))
                Text("Sleep first. Step & food goals are softened.")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.sleep.opacity(0.08)))
    }

    /// One entry point for logging: food (voice first) or a workout.
    private var addButton: some View {
        Menu {
            Button { showWorkoutLog = true } label: { Label("Workout", systemImage: "figure.run") }
            Button { voiceType = nil; showVoiceLog = true } label: { Label("Food", systemImage: "fork.knife") }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 66, height: 66)
                .background(Circle().fill(Palette.ink))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Add food or workout")
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .sensoryFeedback(.impact, trigger: showVoiceLog)
    }
}

struct CoachCard: View {
    var suggestions: [Suggestion]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("NEXT UP")
                .font(.system(size: 12, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.bottom, 10)
            if let first = suggestions.first {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: first.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(first.color)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(.white.opacity(0.1)))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(first.title).font(.system(size: 20, weight: .bold))
                        Text(first.detail).font(.system(size: 15)).foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
            ForEach(suggestions.dropFirst().prefix(2)) { s in
                Divider().overlay(.white.opacity(0.12)).padding(.vertical, 12)
                HStack(spacing: 12) {
                    Image(systemName: s.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(s.color)
                        .frame(width: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.system(size: 15, weight: .semibold))
                        Text(s.detail).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24).fill(Palette.ink))
        .animation(.smooth, value: suggestions)
    }
}

struct CaloriesCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let plan = state.plan
        let left = plan.calories - state.caloriesToday
        Card {
            VStack(spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(abs(left).formatted())
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text(left >= 0 ? "Calories left" : "Calories over")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    ZStack {
                        RingView(progress: Double(state.caloriesToday) / Double(max(plan.calories, 1)), color: Palette.food, lineWidth: 10)
                        Image(systemName: "flame.fill").font(.system(size: 22)).foregroundStyle(Palette.food)
                    }
                    .frame(width: 84, height: 84)
                }
                HStack(spacing: 10) {
                    macro("Protein", state.proteinToday, plan.protein, Palette.protein)
                    macro("Carbs", state.carbsToday, plan.carbs, Palette.carbs)
                    macro("Fat", state.fatToday, plan.fat, Palette.fat)
                }
            }
            .foregroundStyle(Palette.ink)
        }
    }

    private func macro(_ name: String, _ value: Int, _ goal: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            Text("\(value)/\(goal)g").font(.system(size: 15, weight: .semibold))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.15))
                    Capsule().fill(color).frame(width: geo.size.width * min(Double(value) / Double(max(goal, 1)), 1))
                }
            }
            .frame(height: 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MealsSection: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Meals").font(.system(size: 20, weight: .bold)).foregroundStyle(Palette.ink).padding(.top, 6)
            if state.todayMeals.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "mic.fill").foregroundStyle(Palette.secondary)
                    Text("Tap the mic and say what you ate.\n“Two eggs, toast and a coffee”")
                        .font(.system(size: 15)).foregroundStyle(Palette.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20).fill(Palette.card))
            } else {
                ForEach(state.todayMeals) { meal in
                    MealRow(meal: meal)
                        .contextMenu {
                            Button(role: .destructive) { withAnimation { state.deleteMeal(meal) } } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
        }
    }
}

struct MealRow: View {
    var meal: Meal

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: meal.type.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.food)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.food.opacity(0.1)))
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text("\(meal.type.title) · \(meal.date.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(meal.calories) kcal").font(.system(size: 15, weight: .semibold, design: .rounded))
                Text("P\(meal.protein) C\(meal.carbs) F\(meal.fat)").font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Palette.stroke))
    }
}

struct FocusSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("How's your week?").font(.system(size: 28, weight: .bold)).padding(.top, 28)
            OptionCard(symbol: "circle.hexagongrid", title: "Normal", subtitle: "Balanced goals for food, steps and sleep",
                       selected: !state.focusSleep) { state.focusSleep = false; dismiss() }
            OptionCard(symbol: "moon.fill", title: "Very busy", subtitle: "Can't train much — focus on sleep",
                       selected: state.focusSleep) { state.focusSleep = true; dismiss() }
            Text("In a busy period Vita moves your bedtime earlier, lowers your step goal and stops calorie-cutting so you keep your energy.")
                .font(.system(size: 14)).foregroundStyle(Palette.secondary)
            Spacer()
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
    }
}

struct ScoreCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let score = state.todayScore
        Card {
            HStack(spacing: 18) {
                ScoreDial(score: score.total).frame(width: 88, height: 88)
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("Vita Score").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                        Spacer(minLength: 4)
                        if let delta = state.weekDelta { DeltaBadge(delta: delta) }
                    }
                    ForEach(VitaScore.Part.allCases, id: \.self) { PartBar(part: $0, value: score.value($0)) }
                }
            }
        }
        .animation(.smooth, value: score)
    }
}
