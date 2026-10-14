import SwiftUI

struct TodayView: View {
    @Environment(AppState.self) private var state
    @State private var showVoiceLog = false
    @State private var showFocus = false
    @State private var voiceType: MealType?
    @State private var showSleepCheckIn = false
    @State private var showWorkoutLog = false
    @State private var selectedDay: SelectedDay?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let compact = geo.size.height < 640
                VStack(alignment: .leading, spacing: 0) {
                    header(compact: compact)
                    gap(compact)
                    WeekStrip(compact: compact) { selectedDay = SelectedDay(date: $0) }
                    gap(compact)
                    WeekScoreCard(compact: compact)
                    gap(compact)
                    WeekRows(compact: compact,
                             onFood: { voiceType = nil; showVoiceLog = true },
                             onMove: { showWorkoutLog = true },
                             onSleep: { showSleepCheckIn = true })
                    Spacer(minLength: compact ? 8 : 14)
                    HStack(alignment: .bottom, spacing: 12) {
                        CoachCard(suggestions: state.suggestions, compact: true, detailLines: compact ? 1 : 2)
                        Color.clear.frame(width: 66, height: 66)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .background(Color.white)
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
            .sheet(item: $selectedDay) { DayPlaceholderSheet(day: $0.date).presentationDetents([.medium, .large]) }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await state.askForWorkoutAccessIfNeeded()
                await state.refreshHealth()
                if state.needsSleepCheckIn && !showVoiceLog && !showFocus { showSleepCheckIn = true }
            }
        }
    }

    /// Space between blocks: grows a little on tall phones, never below what small ones can afford.
    private func gap(_ compact: Bool) -> some View {
        Spacer(minLength: compact ? 8 : 14).frame(maxHeight: compact ? 14 : 24)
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

    private func header(compact: Bool) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                Text("This week").font(.system(size: compact ? 28 : 34, weight: .bold))
                if state.focusSleep {
                    Text("Sleep first, goals softened")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.sleep)
                }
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
        .padding(.top, compact ? 4 : 12)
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

private struct SelectedDay: Identifiable {
    let date: Date
    var id: Date { date }
}

private extension VitaScore {
    /// Green when the day went well, amber when so-so, red when it didn't.
    static func color(for total: Int) -> Color {
        total >= 80 ? Palette.steps : total >= 60 ? Palette.carbs : Palette.protein
    }
}

/// Mon–Sun (or the user's own first weekday); each ring is that day's Vita Score.
private struct WeekStrip: View {
    @Environment(AppState.self) private var state
    var compact: Bool
    var onSelectDay: (Date) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(state.weekDays, id: \.self) { day in
                let isToday = Calendar.current.isDateInToday(day)
                let score = state.dayScore(day)
                let total = score?.total ?? 0
                let color = total > 0 ? VitaScore.color(for: total) : Palette.secondary
                Button { onSelectDay(day) } label: {
                    VStack(spacing: compact ? 4 : 7) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 12, weight: isToday ? .bold : .semibold))
                            .foregroundStyle(isToday ? Palette.ink : Palette.secondary)
                        ZStack {
                            if total > 0 {
                                RingView(progress: Double(total) / 100, color: color, lineWidth: 4)
                                Text("\(total)")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(Palette.ink)
                            } else {
                                Circle().stroke(Palette.track, lineWidth: 4)
                            }
                        }
                        .frame(width: compact ? 32 : 38, height: compact ? 32 : 38)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 5 : 8)
                    .background(RoundedRectangle(cornerRadius: 14).fill(isToday ? Palette.card : .clear))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(isToday ? Palette.stroke : .clear))
                    .opacity(score == nil ? 0.45 : 1)
                }
                .buttonStyle(PressableStyle())
                .disabled(score == nil)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide)) + (total > 0 ? ", score \(total)" : ""))
            }
        }
    }
}

private struct WeekScoreCard: View {
    @Environment(AppState.self) private var state
    var compact: Bool

    var body: some View {
        let week = state.weekScore
        Card(padding: compact ? 12 : 18) {
            HStack(spacing: 16) {
                Group {
                    if let week {
                        ScoreDial(score: week.total, lineWidth: compact ? 7 : 10, fontSize: compact ? 22 : 32)
                    } else {
                        ZStack {
                            Circle().stroke(Palette.track, lineWidth: compact ? 7 : 10)
                            Text("–").font(.system(size: compact ? 22 : 32, weight: .bold, design: .rounded))
                                .foregroundStyle(Palette.secondary)
                        }
                    }
                }
                .frame(width: compact ? 60 : 88, height: compact ? 60 : 88)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Week score").font(.system(size: 15, weight: .semibold))
                        Spacer(minLength: 4)
                        if let delta = state.weekScoreDelta { DeltaBadge(delta: delta, label: "vs last week") }
                    }
                    hint(week).font(.system(size: 15)).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Palette.ink)
        }
        .animation(.smooth, value: week)
    }

    private func hint(_ week: VitaScore?) -> Text {
        guard let week else { return Text("Log a meal or last night's sleep to start your week.") }
        guard let weakest = week.weakest else { return Text("Balanced week. Keep it up.") }
        return Text(weakest.title).foregroundStyle(weakest.color).fontWeight(.semibold)
            + Text(" is holding your week back")
    }
}

/// Food, Move and Sleep for the week, one row each; tapping a row logs that thing.
private struct WeekRows: View {
    @Environment(AppState.self) private var state
    var compact: Bool
    var onFood: () -> Void
    var onMove: () -> Void
    var onSleep: () -> Void

    var body: some View {
        let rows = state.focusSleep ? [sleep, food, move] : [food, move, sleep]
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider().overlay(Palette.stroke).padding(.leading, 64) }
                row
            }
        }
        .background(RoundedRectangle(cornerRadius: 22).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.stroke, lineWidth: 1))
    }

    private var food: WeekRow {
        let plan = state.plan
        let left = plan.calories - state.caloriesToday
        let days = state.daysOnCalorieTarget
        return WeekRow(symbol: "flame.fill", color: Palette.food, title: "Food",
                       value: "\(days)/7 days on target",
                       detail: state.caloriesToday == 0 ? "\(plan.calories.formatted()) kcal to eat today"
                           : left >= 0 ? "\(left.formatted()) kcal left today" : "\((-left).formatted()) kcal over today",
                       progress: Double(days) / 7, compact: compact, action: onFood)
    }

    private var move: WeekRow {
        let goal = state.plan.weeklyActiveMinutes
        let done = state.weekActiveMinutes
        return WeekRow(symbol: "figure.run", color: Palette.steps, title: "Move",
                       value: "\(done) of \(goal) min",
                       detail: state.healthConnected ? "\(state.stepsToday.formatted()) steps today"
                           : "Workouts you log count toward your week",
                       progress: Double(done) / Double(max(goal, 1)), compact: compact, action: onMove)
    }

    private var sleep: WeekRow {
        let goal = state.plan.sleepHours
        let average = state.weekSleepAverage
        let last = state.lastNightSleep
        return WeekRow(symbol: "moon.fill", color: Palette.sleep, title: "Sleep",
                       value: average.map { "\(Coach.formatHours($0)) avg" } ?? "No nights yet",
                       detail: (last > 0 ? "Last night \(Coach.formatHours(last))" : "Tap to log last night")
                           + " · goal \(Coach.formatHours(goal))",
                       progress: (average ?? 0) / goal, compact: compact, action: onSleep)
    }
}

private struct WeekRow: View {
    var symbol: String
    var color: Color
    var title: String
    var value: String
    var detail: String
    var progress: Double
    var compact: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(color.opacity(0.12)))
                VStack(alignment: .leading, spacing: compact ? 4 : 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title).font(.system(size: 16, weight: .semibold))
                        Spacer(minLength: 8)
                        Text(value).font(.system(size: 15, weight: .semibold, design: .rounded))
                            .contentTransition(.numericText())
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(color.opacity(0.15))
                            Capsule().fill(color).frame(width: geo.size.width * min(max(progress, 0), 1))
                        }
                    }
                    .frame(height: 5)
                    Text(detail).font(.system(size: 13)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, compact ? 7 : 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Stand-in until the real day view lands: what was logged that day.
private struct DayPlaceholderSheet: View {
    @Environment(AppState.self) private var state
    var day: Date

    var body: some View {
        let cal = Calendar.current
        let meals = state.meals.filter { cal.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
        let workouts = state.workouts.filter { cal.isDate($0.date, inSameDayAs: day) }
        let sleep = state.sleepHistory.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        NavigationStack {
            List {
                Section("Sleep") {
                    Text(sleep > 0 ? Coach.formatHours(sleep) : "Not logged")
                }
                Section("Meals") {
                    if meals.isEmpty { Text("Nothing logged").foregroundStyle(Palette.secondary) }
                    ForEach(meals) { meal in
                        LabeledContent(meal.title, value: "\(meal.calories) kcal")
                    }
                }
                Section("Workouts") {
                    if workouts.isEmpty { Text("Nothing logged").foregroundStyle(Palette.secondary) }
                    ForEach(workouts) { w in
                        LabeledContent(w.kind.title, value: "\(w.minutes) min")
                    }
                }
            }
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month()))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct CoachCard: View {
    var suggestions: [Suggestion]
    /// Just the top suggestion, a little tighter.
    var compact = false
    var detailLines = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("NEXT UP")
                .font(.system(size: 12, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.bottom, compact ? 8 : 10)
            if let first = suggestions.first {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: first.symbol)
                        .font(.system(size: compact ? 15 : 17, weight: .semibold))
                        .foregroundStyle(first.color)
                        .frame(width: compact ? 34 : 40, height: compact ? 34 : 40)
                        .background(Circle().fill(.white.opacity(0.1)))
                    VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                        Text(first.title).font(.system(size: compact ? 17 : 20, weight: .bold)).lineLimit(compact ? 1 : nil)
                        Text(first.detail).font(.system(size: compact ? 14 : 15)).foregroundStyle(.white.opacity(0.75))
                            .lineLimit(compact ? detailLines : nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            ForEach(suggestions.dropFirst().prefix(compact ? 0 : 2)) { s in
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
        .padding(compact ? 16 : 18)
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
