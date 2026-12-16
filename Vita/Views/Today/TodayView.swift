import SwiftUI

/// Home: the picked day first. A slim week strip picks the day (three dots under each: sleep, walking, food), one line
/// sums up the week, then the day's food (calorie ring, macros, dictation), sleep and walking, and at the bottom what to
/// do next. Fits on one screen on a regular iPhone; it scrolls only when it must (small phones, large text).
struct TodayView: View {
    @Environment(AppState.self) private var state
    @State private var showVoiceLog = false
    @State private var showFoodLog = false
    @State private var voiceType: MealType?
    @State private var showWorkoutLog = false
    @State private var showFocus = false
    @State private var detailDay: SelectedDay?
    /// 0 is this week, -1 last week…
    @State private var weekOffset = 0
    /// The day the page shows.
    @State private var selected = Calendar.vita.startOfDay(for: .now)
    @State private var lastActive = Date.now
    @Environment(\.scenePhase) private var scenePhase

    private var cal: Calendar { .vita }

    var body: some View {
        let days = state.daySummaries()
        let goals = state.insightGoals
        let now = Date.now
        let marks = state.dayMarks(days)
        let week = weekDays
        let isToday = cal.isDateInToday(selected)

        NavigationStack {
            GeometryReader { screen in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(isToday: isToday)

                    WeekStrip(days: week, marks: marks, selected: selected,
                              canGoForward: weekOffset < 0,
                              onSelect: { selected = cal.startOfDay(for: $0) },
                              onMoveWeek: moveWeek)

                    WeekLine(title: weekTitle,
                             tally: Insights.week(days, containing: week.first ?? now, goals: goals, today: now, calendar: cal),
                             workoutGoal: goals.weeklyWorkoutMinutes)

                    FoodCard(day: selected,
                             onVoice: { voiceType = nil; showVoiceLog = true },
                             onDishes: { showFoodLog = true })
                        .padding(.top, 4)

                    HStack(alignment: .top, spacing: 10) {
                        SleepTile(day: selected)
                        MoveTile(day: selected, onWorkout: { showWorkoutLog = true })
                    }

                    // Plain text, no card, kept just above the tab bar.
                    Spacer(minLength: 6)
                    if isToday {
                        NextUpText(suggestion: state.nextUp) { act(on: $0) }
                    } else {
                        DaySummaryText(day: selected) { detailDay = SelectedDay(date: selected) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
                .frame(minHeight: screen.size.height, alignment: .top)
                .foregroundStyle(Palette.ink)
                .animation(.smooth(duration: 0.25), value: selected)
            }
            .scrollBounceBehavior(.basedOnSize)
            }
            .background(Palette.background)
            .safeAreaInset(edge: .top, spacing: 0) { StatusBarShield() }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showVoiceLog) { VoiceLogSheet(initialType: voiceType, day: selected) }
            .sheet(isPresented: $showFoodLog) { FoodLogSheet(day: selected) }
            .sheet(isPresented: $showWorkoutLog) { WorkoutLogSheet(day: selected).workoutSheetStyle() }
            .sheet(isPresented: $showFocus) { FocusSheet().presentationDetents([.fraction(0.75), .large]) }
            .sheet(item: $detailDay) { DayDetailView(day: $0.date) }
            .onChange(of: state.pendingVoiceLog) { _, _ in openRequestedVoiceLog() }
            .onAppear { openRequestedVoiceLog(); openRequestedWorkoutLog() }
            .onChange(of: state.pendingWorkoutLog) { _, _ in openRequestedWorkoutLog() }
            .sensoryFeedback(.selection, trigger: selected)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                // Coming back on a new day: start from today again.
                if !cal.isDate(lastActive, inSameDayAs: .now) { goToToday() }
                lastActive = .now
                await state.askForWorkoutAccessIfNeeded()
                state.reloadShared()
                await state.refreshHealth()
            }
        }
    }

    private var weekDays: [Date] {
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: .now)?.start,
              let start = cal.date(byAdding: .weekOfYear, value: weekOffset, to: thisWeek) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private func moveWeek(_ delta: Int) {
        let next = min(weekOffset + delta, 0)
        guard next != weekOffset else { return }
        weekOffset = next
        if weekOffset == 0 {
            selected = cal.startOfDay(for: .now)
        } else if let last = weekDays.last {
            selected = cal.startOfDay(for: last)
        }
    }

    private func goToToday() {
        weekOffset = 0
        selected = cal.startOfDay(for: .now)
    }

    /// The "Next up" card's action: log that meal, or a workout.
    private func act(on s: Suggestion) {
        switch s.kind {
        case .meal: voiceType = s.meal; showVoiceLog = true
        case .walk, .workout: showWorkoutLog = true
        case .sleep, .focus: break
        }
    }

    private func openRequestedWorkoutLog() {
        guard state.pendingWorkoutLog else { return }
        state.pendingWorkoutLog = false
        goToToday()
        showWorkoutLog = true
    }

    private func openRequestedVoiceLog() {
        guard let request = state.pendingVoiceLog else { return }
        state.pendingVoiceLog = nil
        goToToday()
        voiceType = request.meal
        showVoiceLog = true
    }

    private var weekTitle: String {
        switch weekOffset {
        case 0: "This week"
        case -1: "Last week"
        default: "\(-weekOffset) weeks ago"
        }
    }

    /// "Tuesday, Dec 15 / Today", or for another day "Dec 14 · Back to today / Monday". Busy week and the day's full
    /// list on the right.
    private func header(isToday: Bool) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(isToday ? selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                                 : selected.formatted(.dateTime.month(.abbreviated).day()))
                        .foregroundStyle(Palette.secondary)
                    if !isToday {
                        Text("·").foregroundStyle(Palette.secondary)
                        Button("Back to today") { goToToday() }
                            .foregroundStyle(Palette.sleep)
                    }
                }
                .font(.system(size: 15, weight: .medium))
                Text(isToday ? "Today" : selected.formatted(.dateTime.weekday(.wide)))
                    .font(.system(size: 34, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                Button { showFocus = true } label: {
                    Label("Busy week", systemImage: state.focusSleep ? "moon.fill" : "moon")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 13).frame(height: 36)
                        .foregroundStyle(state.focusSleep ? .white : Palette.ink)
                        .background(Capsule().fill(state.focusSleep ? Palette.sleep : Palette.card))
                }
                .buttonStyle(PressableStyle())
                .accessibilityValue(state.focusSleep ? "On: lighter goals, more sleep" : "Off")
                Button { detailDay = SelectedDay(date: selected) } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Palette.card))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Everything logged that day")
            }
            .padding(.bottom, 6)
        }
        .padding(.top, 12)
    }
}

private struct SelectedDay: Identifiable {
    let date: Date
    var id: Date { date }
}

private enum Pillar: CaseIterable {
    case sleep, move, food

    var color: Color {
        switch self {
        case .sleep: Palette.sleep
        case .move: Palette.steps
        case .food: Palette.food
        }
    }

    func mark(_ m: Insights.DayMarks?) -> Insights.Mark? {
        switch self {
        case .sleep: m?.sleep
        case .move: m?.move
        case .food: m?.food
        }
    }
}

// MARK: Week

/// Seven days to pick from, each with three dots (sleep, walking, food): bright when the goal was met, faint when
/// missed, half while today is still open. Swipe for other weeks.
private struct WeekStrip: View {
    var days: [Date]
    var marks: [Date: Insights.DayMarks]
    var selected: Date
    var canGoForward: Bool
    var onSelect: (Date) -> Void
    var onMoveWeek: (Int) -> Void

    var body: some View {
        let cal = Calendar.vita
        let today = cal.startOfDay(for: .now)
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element) { index, day in
                let isToday = cal.isDate(day, inSameDayAs: today)
                let isSelected = cal.isDate(day, inSameDayAs: selected)
                let isFuture = cal.startOfDay(for: day) > today
                let m = marks[cal.startOfDay(for: day)]
                Button { onSelect(day) } label: {
                    VStack(spacing: 5) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                        Text("\(cal.component(.day, from: day))")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(isSelected ? Palette.onInk : isFuture ? Palette.secondary.opacity(0.6) : Palette.ink)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 13).fill(isSelected ? Palette.ink : .clear))
                            .overlay(RoundedRectangle(cornerRadius: 13)
                                .stroke(isToday && !isSelected ? Palette.ink : .clear, lineWidth: 1.5))
                        HStack(spacing: 3) {
                            ForEach(Pillar.allCases, id: \.self) { p in
                                Circle().fill(dot(isFuture ? nil : p.mark(m), p.color)).frame(width: 5, height: 5)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .disabled(isFuture)
                .accessibilityIdentifier("day-\(index)")
                .accessibilityLabel(label(day, m, isFuture: isFuture))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height), abs(v.translation.width) > 50 else { return }
            if v.translation.width > 0 { onMoveWeek(-1) } else if canGoForward { onMoveWeek(1) }
        })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Previous week") { onMoveWeek(-1) }
        .accessibilityAction(named: "Next week") { if canGoForward { onMoveWeek(1) } }
    }

    private func dot(_ mark: Insights.Mark?, _ color: Color) -> Color {
        switch mark {
        case .met: color
        case .missed: color.opacity(0.3)
        case .pending: color.opacity(0.55)
        case .noData, nil: Palette.track
        }
    }

    private func label(_ day: Date, _ m: Insights.DayMarks?, isFuture: Bool) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day())
        guard !isFuture, let m else { return date }
        return "\(date). Sleep \(m.sleep.spoken), walking \(m.move.spoken), food \(m.food.spoken)"
    }
}

/// "This week · 30 / 150 min · 6h 59m avg": the week in one line; the full story is in Stats.
private struct WeekLine: View {
    var title: String
    var tally: Insights.WeekTally
    var workoutGoal: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
            chip("dumbbell.fill", Palette.steps, "\(tally.workoutMinutes) / \(workoutGoal) min")
                .accessibilityLabel("Workouts \(tally.workoutMinutes) of \(workoutGoal) minutes")
            if let avg = tally.sleepAverage {
                chip("moon.fill", Palette.sleep, "\(Coach.formatHours(avg)) avg")
                    .accessibilityLabel("Sleep average \(Coach.formatHours(avg))")
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func chip(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
            Text(text).font(.system(size: 13, weight: .semibold))
        }
        .padding(.horizontal, 10).frame(height: 28)
        .background(Capsule().fill(Palette.surface))
        .overlay(Capsule().stroke(Palette.stroke, lineWidth: 1))
    }
}

// MARK: Day

/// A card with a soft glow of its colour in the top corner.
private struct GlowCard<Content: View>: View {
    var color: Color
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 26)
                    .fill(Palette.surface)
                    .overlay(RadialGradient(colors: [color.opacity(0.28), .clear], center: .topTrailing,
                                            startRadius: 0, endRadius: 240))
                    .clipShape(RoundedRectangle(cornerRadius: 26))
            }
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Palette.stroke, lineWidth: 1))
    }
}

/// A rounded bar filled to `value` (0…1).
private struct ProgressBar: View {
    var value: Double
    var color: Color
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule().fill(color).frame(width: max(value > 0 ? height : 0, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        .animation(.smooth, value: value)
    }
}

/// The day's food: calorie ring, protein / carbs / fat against the plan, and the two ways to log.
private struct FoodCard: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onVoice: () -> Void
    var onDishes: () -> Void

    var body: some View {
        let meals = state.meals(on: day)
        let plan = state.plan
        let kcal = meals.reduce(0) { $0 + $1.calories }
        GlowCard(color: Palette.food) {
            VStack(spacing: 14) {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Palette.track, lineWidth: 10)
                        Circle()
                            .trim(from: 0, to: min(Double(kcal) / Double(max(plan.calories, 1)), 1))
                            .stroke(Palette.food, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 1) {
                            Text(kcal.formatted())
                                .font(.system(size: 26, weight: .heavy, design: .rounded))
                                .contentTransition(.numericText())
                            Text("of \(plan.calories.formatted()) kcal")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Palette.secondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 12)
                    }
                    .frame(width: 124, height: 124)
                    .animation(.smooth, value: kcal)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(kcal) of \(plan.calories) calories, \(meals.count) meal\(meals.count == 1 ? "" : "s")")

                    VStack(spacing: 7) {
                        macro("Protein", meals.reduce(0) { $0 + $1.protein }, plan.protein, Palette.protein)
                        macro("Carbs", meals.reduce(0) { $0 + $1.carbs }, plan.carbs, Palette.carbs)
                        macro("Fat", meals.reduce(0) { $0 + $1.fat }, plan.fat, Palette.fat)
                    }
                }

                HStack(spacing: 10) {
                    Button(action: onVoice) {
                        // Logs to the day shown. Without AI features the sheet offers them and lets you type instead.
                        HStack(spacing: 10) {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Palette.food))
                            Text("Dictate what you ate")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.trailing, 6)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        // White in light mode, near-black in dark, with a thin orange edge.
                        .background(Capsule().fill(Palette.button))
                        .overlay(Capsule().stroke(Palette.food.opacity(0.55), lineWidth: 1))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("log-food")
                    Button(action: onDishes) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 46, height: 46)
                            .background(Circle().fill(Palette.ink.opacity(0.08)))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("My dishes")
                }
            }
        }
    }

    private func macro(_ name: String, _ value: Int, _ goal: Int, _ color: Color) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(name).foregroundStyle(Palette.secondary)
                Spacer(minLength: 4)
                Text("\(value) / \(goal) g").fontWeight(.semibold).monospacedDigit()
            }
            .font(.system(size: 12.5))
            .lineLimit(1)
            ProgressBar(value: Double(value) / Double(max(goal, 1)), color: color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(value) of \(goal) grams")
    }
}

/// Shared layout of the sleep and walking tiles: label, big value, detail, a bar to the goal and two buttons.
private struct PillarTile<Actions: View>: View {
    var color: Color
    var symbol: String
    var label: String
    var value: String
    var detail: String
    var progress: Double
    @ViewBuilder var actions: Actions

    var body: some View {
        GlowCard(color: color, padding: 13) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: symbol).foregroundStyle(color)
                    Text(label).foregroundStyle(Palette.secondary)
                }
                .font(.system(size: 12.5, weight: .semibold))
                Text(value)
                    .font(.system(size: 25, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                    .padding(.top, 4)
                Text(detail)
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                ProgressBar(value: progress, color: color).padding(.top, 9)
                HStack(spacing: 6) { actions }.padding(.top, 10)
            }
            .animation(.smooth, value: value)
        }
    }
}

/// A half-width tile button: tinted, or filled when done.
private func tileButton(_ text: String, color: Color, filled: Bool = false, check: Bool = false,
                        action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack(spacing: 3) {
            if check { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            Text(text)
        }
        .font(.system(size: 14, weight: .bold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .foregroundStyle(filled ? .white : color)
        .background(Capsule().fill(filled ? color : color.opacity(0.16)))
    }
    .buttonStyle(PressableStyle())
}

private struct SleepTile: View {
    @Environment(AppState.self) private var state
    var day: Date

    var body: some View {
        let known = state.sleepHours(for: day)
        let hours = known > 0 ? known : state.usualSleepHours
        let source: String = switch state.sleepSource(for: day) {
        case .saved: "adjusted"
        case .measured: "Apple Health"
        case .assumed: "your usual"
        }
        PillarTile(color: Palette.sleep, symbol: "moon.fill",
                   label: Calendar.current.isDateInToday(day) ? "Last night" : "Night before",
                   value: Coach.formatHours(hours),
                   detail: "of \(Coach.formatHours(state.plan.sleepHours)) · \(source)",
                   progress: hours / max(state.plan.sleepHours, 1)) {
            tileButton("−30", color: Palette.sleep) { state.adjustSleep(on: day, by: -30) }
                .accessibilityLabel("30 minutes less sleep")
            tileButton("+30", color: Palette.sleep) { state.adjustSleep(on: day, by: 30) }
                .accessibilityLabel("30 minutes more sleep")
        }
    }
}

private struct MoveTile: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onWorkout: () -> Void

    var body: some View {
        let presets = Array(state.activityPresets.prefix(2))
        let walked = Int(state.walkHistory.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0)
        let minutes = state.workoutMinutes(on: day)
        PillarTile(color: Palette.steps, symbol: "figure.walk", label: "Walked",
                   value: formatMeters(walked),
                   detail: "of \(formatMeters(state.plan.walkMeters))" + (minutes > 0 ? " · \(minutes) min" : ""),
                   progress: Double(walked) / Double(max(state.plan.walkMeters, 1))) {
            if presets.isEmpty {
                tileButton("Log workout", color: Palette.steps, action: onWorkout)
            } else {
                ForEach(presets) { preset in
                    let done = state.presetDone(preset, on: day)
                    tileButton(preset.shortTitle, color: Palette.steps, filled: done, check: done) {
                        state.togglePreset(preset, on: day)
                    }
                    .accessibilityLabel(preset.title)
                    .accessibilityValue(done ? "Done" : "Not done")
                }
            }
        }
    }
}

/// What to do next (today), as plain text: mostly the next meal (one of your dishes, or with AI features an AI idea),
/// or sleep or a walk when food is on track.
private struct NextUpText: View {
    @Environment(AppState.self) private var state
    var suggestion: Suggestion
    var onAct: (Suggestion) -> Void

    var body: some View {
        let ai = state.aiIdea(for: suggestion)
        let parts = lines(ai)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: suggestion.symbol).foregroundStyle(suggestion.color)
                Text(label)
            }
            .font(.system(size: 11, weight: .bold))
            .kerning(0.7)
            .foregroundStyle(Palette.secondary)

            (Text(parts.main).foregroundStyle(Palette.ink)
             + Text(parts.extra.isEmpty ? "" : " · " + parts.extra).foregroundStyle(Palette.secondary).fontWeight(.medium))
                .font(.system(size: 19, weight: .semibold))
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)

            if suggestion.kind == .meal, let meal = suggestion.meal {
                ViewThatFits(in: .horizontal) {
                    mealLinks(meal, ai: ai, compact: false)
                    mealLinks(meal, ai: ai, compact: true)
                }
                .padding(.top, 1)
            } else if let action {
                Button { onAct(suggestion) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: action.symbol).font(.system(size: 13, weight: .bold))
                        Text(action.title)
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.food)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .padding(.top, 1)
                .accessibilityIdentifier("next-up")
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.smooth(duration: 0.25), value: ai)
        .task(id: state.aiNextUpKey(for: suggestion)) { await state.loadAINextUp() }
    }

    /// "Log it" (one of your dishes), "Dictate lunch" and, for an AI idea, "Another idea" (just the icon when tight).
    private func mealLinks(_ meal: MealType, ai: AppState.AINextUp?, compact: Bool) -> some View {
        HStack(spacing: 16) {
            if let dish = loggable(ai) {
                link("Log it", "plus.circle.fill") { state.logDish(dish, as: meal) }
                    .accessibilityIdentifier("next-up-log")
            }
            link("Dictate \(meal.title.lowercased())", "mic.fill") { onAct(suggestion) }
                .accessibilityIdentifier("next-up")
            if ai != nil, state.canAskAnotherIdea(for: suggestion) {
                Button { Task { await state.loadAINextUp(another: true) } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .symbolEffect(.pulse, isActive: state.aiNextUpLoading)
                        if !compact { Text("Another idea") }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.food)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .disabled(state.aiNextUpLoading)
                .accessibilityLabel("Another idea")
                .accessibilityIdentifier("next-up-another")
            }
        }
        .fixedSize()
    }

    private func link(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                Text(title)
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.food)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    /// The dish "Log it" logs: the AI idea when it's one of yours, else the dish picked from yours.
    private func loggable(_ ai: AppState.AINextUp?) -> Dish? {
        if let ai { return state.dish(named: ai.idea.name) }
        return suggestion.dish
    }

    private var label: String {
        let what: String = if let meal = suggestion.meal { meal.title } else {
            switch suggestion.kind {
            case .sleep: "Sleep"
            case .walk: "Walk"
            case .workout: "Workout"
            case .meal: "Food"
            case .focus: "Today"
            }
        }
        return "NEXT UP · \(what.uppercased())"
    }

    /// An AI idea reads "Poke bowl · 600 kcal · reason"; one of your dishes "Poke bowl · 600 kcal · from your dishes";
    /// other meals "Wholegrain wrap with turkey · ~810 kcal"; the rest "Title · detail".
    private func lines(_ ai: AppState.AINextUp?) -> (main: String, extra: String) {
        if let idea = ai?.idea {
            return (idea.name, idea.reason.isEmpty ? "\(idea.kcal) kcal" : "\(idea.kcal) kcal · \(idea.reason)")
        }
        if suggestion.kind == .meal, let dish = suggestion.dish {
            return (dish.name, "\(dish.calories) kcal · from your dishes")
        }
        if suggestion.kind == .meal, suggestion.detail.hasPrefix("~"),
           let dot = suggestion.detail.range(of: " · ") {
            return (String(suggestion.detail[dot.upperBound...]), String(suggestion.detail[..<dot.lowerBound]))
        }
        return (suggestion.title, suggestion.detail)
    }

    private var action: (title: String, symbol: String)? {
        switch suggestion.kind {
        case .meal:
            let meal = (suggestion.meal ?? .snack).title.lowercased()
            return ("Dictate \(meal)", "mic.fill")
        case .walk, .workout: return ("Log a workout", "figure.walk")
        case .sleep, .focus: return nil
        }
    }
}

/// Another day: one line on what was eaten, and the way to everything logged that day.
private struct DaySummaryText: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onShowAll: () -> Void

    var body: some View {
        let meals = state.meals(on: day)
        let kcal = meals.reduce(0) { $0 + $1.calories }
        let plan = state.plan
        let protein = meals.reduce(0) { $0 + $1.protein }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet")
                Text(day.formatted(.dateTime.weekday(.wide)).uppercased())
            }
            .font(.system(size: 11, weight: .bold))
            .kerning(0.7)
            .foregroundStyle(Palette.secondary)

            Group {
                if meals.isEmpty {
                    Text("Nothing logged").foregroundStyle(Palette.ink)
                        + Text(" · dictate what you ate that day").foregroundStyle(Palette.secondary).fontWeight(.medium)
                } else {
                    Text("\(meals.count) meal\(meals.count == 1 ? "" : "s") · \(kcal.formatted()) kcal").foregroundStyle(Palette.ink)
                        + Text(" · " + verdict(kcal: kcal, plan: plan.calories, protein: protein, proteinGoal: plan.protein))
                            .foregroundStyle(Palette.secondary).fontWeight(.medium)
                }
            }
            .font(.system(size: 19, weight: .semibold))
            .lineLimit(2)
            .minimumScaleFactor(0.85)

            Button(action: onShowAll) {
                HStack(spacing: 5) {
                    Text("See everything that day")
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 1)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func verdict(kcal: Int, plan: Int, protein: Int, proteinGoal: Int) -> String {
        let ratio = Double(kcal) / Double(max(plan, 1))
        let food = ratio < 0.85 ? "under plan" : ratio > 1.1 ? "over plan" : "on plan"
        return protein >= proteinGoal ? "\(food), protein met" : food
    }
}

struct FocusSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let normal = Plan.make(for: state.profile, focusSleep: false)
        let busy = Plan.make(for: state.profile, focusSleep: true)
        VStack(alignment: .leading, spacing: 16) {
            Text("How's your week?").font(.system(size: 28, weight: .bold)).padding(.top, 28)
            OptionCard(symbol: "circle.hexagongrid", title: "Normal week", subtitle: "Your usual goals",
                       selected: !state.focusSleep) { state.focusSleep = false; dismiss() }
            OptionCard(symbol: "moon.fill", title: "Busy week", subtitle: "Lighter goals, more sleep",
                       selected: state.focusSleep) { state.focusSleep = true; dismiss() }
            VStack(alignment: .leading, spacing: 8) {
                Text("A busy week changes").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
                change("figure.walk", "Walking", formatMeters(normal.walkMeters), formatMeters(busy.walkMeters), normal.walkMeters != busy.walkMeters)
                change("dumbbell.fill", "Workouts", "\(normal.weeklyActiveMinutes) min", "\(busy.weeklyActiveMinutes) min",
                       normal.weeklyActiveMinutes != busy.weeklyActiveMinutes)
                change("bed.double.fill", "Sleep", Coach.formatHours(normal.sleepHours), Coach.formatHours(busy.sleepHours), true)
                if normal.calories != busy.calories {
                    change("fork.knife", "Calories", "\(normal.calories.formatted())", "\(busy.calories.formatted()) kcal", true)
                }
            }
            Text("It stays on until you switch back.")
                .font(.system(size: 13)).foregroundStyle(Palette.secondary)
            Spacer()
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
    }

    private func change(_ symbol: String, _ title: String, _ from: String, _ to: String, _ differs: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(Palette.secondary)
            Text(title)
            Spacer()
            if differs {
                Text(from).foregroundStyle(Palette.secondary).strikethrough()
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
            }
            Text(differs ? to : "Same").fontWeight(.semibold)
        }
        .font(.system(size: 15))
    }
}
