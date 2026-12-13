import SwiftUI

/// Home, on one screen: today's score and what to do next, this week as date circles over three lanes
/// (sleep, move, food), and the picked day with quick actions. The month lives in Trends → Months.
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
    /// The day the card under the week shows.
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

        NavigationStack {
            // One screen, no scrolling: the sections share the height and the gaps grow on taller iPhones.
            // Only if it can't fit (small iPhones, large text) does it scroll.
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        gap
                        NowCard(score: state.todayScore, delta: state.weekDelta, next: state.suggestions.first) { kind in
                            switch kind {
                            case .meal: goToToday(); voiceType = nil; showVoiceLog = true
                            case .steps, .workout: goToToday(); showWorkoutLog = true
                            case .sleep, .focus: break
                            }
                        }
                        gap
                        WeekCard(days: week, marks: marks, selected: selected,
                                 tally: Insights.week(days, containing: week.first ?? now, goals: goals, today: now, calendar: cal),
                                 workoutGoal: goals.weeklyWorkoutMinutes,
                                 canGoForward: weekOffset < 0,
                                 onPrevious: { moveWeek(-1) }, onNext: { moveWeek(1) },
                                 onSelect: { selected = cal.startOfDay(for: $0) })
                        gap
                        DayCard(day: selected,
                                onToday: { goToToday() },
                                onDetail: { detailDay = SelectedDay(date: selected) },
                                onVoice: { voiceType = nil; showVoiceLog = true },
                                onDishes: { showFoodLog = true },
                                onWorkout: { showWorkoutLog = true })
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .frame(minHeight: geo.size.height, alignment: .top)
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
        weekOffset = min(weekOffset + delta, 0)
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

    /// Flexible space between sections: at least 12 pt, sharing whatever height is left over.
    private var gap: some View {
        Spacer(minLength: 12).frame(maxHeight: 28)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(state.focusSleep ? Palette.sleep : Palette.secondary)
                Text("Today").font(.system(size: 32, weight: .bold))
            }
            Spacer()
            Button { showFocus = true } label: {
                Label("Busy week", systemImage: state.focusSleep ? "moon.fill" : "moon")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .foregroundStyle(state.focusSleep ? .white : Palette.ink)
                    .background(Capsule().fill(state.focusSleep ? Palette.sleep : Palette.card))
            }
            .buttonStyle(PressableStyle())
            .accessibilityValue(state.focusSleep ? "On: lighter goals, more sleep" : "Off")
        }
        .padding(.top, 8)
    }
}

private struct SelectedDay: Identifiable {
    let date: Date
    var id: Date { date }
}

private enum Pillar: CaseIterable {
    case sleep, move, food

    var symbol: String {
        switch self {
        case .sleep: "moon.fill"
        case .move: "figure.walk"
        case .food: "fork.knife"
        }
    }

    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .move: "Move"
        case .food: "Food"
        }
    }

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

    func tally(_ t: Insights.WeekTally) -> Insights.Tally {
        switch self {
        case .sleep: t.sleep
        case .move: t.move
        case .food: t.food
        }
    }
}

// MARK: Week

/// Option E: tappable date circles, then one lane per area where each segment is a day.
private struct WeekCard: View {
    var days: [Date]
    var marks: [Date: Insights.DayMarks]
    var selected: Date
    var tally: Insights.WeekTally
    var workoutGoal: Int
    var canGoForward: Bool
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onSelect: (Date) -> Void

    var body: some View {
        let cal = Calendar.vita
        let today = cal.startOfDay(for: .now)
        Card(padding: 14) {
            VStack(spacing: 12) {
                HStack {
                    arrow("chevron.left", enabled: true, action: onPrevious).accessibilityLabel("Previous week")
                    Spacer()
                    Text(range).font(.system(size: 15, weight: .semibold)).contentTransition(.numericText())
                    Spacer()
                    arrow("chevron.right", enabled: canGoForward, action: onNext).accessibilityLabel("Next week")
                }

                // Same columns as the lanes below, so each date sits right over its day.
                HStack(spacing: 8) {
                    Color.clear.frame(width: 18, height: 1)
                    HStack(spacing: 4) {
                    ForEach(Array(days.enumerated()), id: \.element) { index, day in
                        let isToday = cal.isDate(day, inSameDayAs: today)
                        let isSelected = cal.isDate(day, inSameDayAs: selected)
                        let isFuture = cal.startOfDay(for: day) > today
                        Button { onSelect(day) } label: {
                            VStack(spacing: 5) {
                                Text(day.formatted(.dateTime.weekday(.narrow)))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Palette.secondary)
                                Text("\(cal.component(.day, from: day))")
                                    .font(.system(size: 14, weight: isToday || isSelected ? .bold : .semibold, design: .rounded))
                                    .foregroundStyle(isSelected ? Palette.onInk : isFuture ? Palette.secondary.opacity(0.6) : Palette.ink)
                                    .frame(width: 32, height: 32)
                                    .background(Circle().fill(isSelected ? Palette.ink : .clear))
                                    .overlay(Circle().stroke(isToday && !isSelected ? Palette.ink : Palette.stroke,
                                                             lineWidth: isToday && !isSelected ? 1.5 : 1))
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(isFuture)
                        .accessibilityIdentifier("day-\(index)")
                        .accessibilityLabel(label(day, marks[cal.startOfDay(for: day)], isFuture: isFuture))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                    }
                }

                VStack(spacing: 9) {
                    ForEach(Pillar.allCases, id: \.self) { p in lane(p, today: today) }
                }

                HStack(spacing: 14) {
                    stat(symbol: "dumbbell.fill", color: Palette.steps, text: "Workouts \(tally.workoutMinutes) of \(workoutGoal) min")
                    if let avg = tally.sleepAverage {
                        stat(symbol: "moon.fill", color: Palette.sleep, text: "Sleep avg \(Coach.formatHours(avg))")
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
            }
        }
    }

    private var range: String {
        guard let first = days.first, let last = days.last else { return "" }
        let sameMonth = Calendar.vita.isDate(first, equalTo: last, toGranularity: .month)
        return first.formatted(.dateTime.month(.abbreviated).day()) + " – "
            + (sameMonth ? last.formatted(.dateTime.day()) : last.formatted(.dateTime.month(.abbreviated).day()))
    }

    private func lane(_ p: Pillar, today: Date) -> some View {
        let cal = Calendar.vita
        let t = p.tally(tally)
        return HStack(spacing: 8) {
            Image(systemName: p.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(p.color)
                .frame(width: 18)
            HStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    let future = cal.startOfDay(for: day) > today
                    LaneSegment(mark: future ? nil : p.mark(marks[cal.startOfDay(for: day)]) ?? .noData, color: p.color,
                                selected: cal.isDate(day, inSameDayAs: selected))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.title): \(t.met) of \(t.of) days on goal")
    }

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 30, height: 30)
                .opacity(enabled ? 1 : 0.25)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
    }

    private func stat(symbol: String, color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
            Text(text).font(.system(size: 12.5, weight: .semibold))
        }
    }

    private func label(_ day: Date, _ m: Insights.DayMarks?, isFuture: Bool) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day())
        guard !isFuture, let m else { return date }
        return "\(date). Sleep \(m.sleep.spoken), move \(m.move.spoken), food \(m.food.spoken)"
    }
}

/// One day in a lane: bright when the goal was met, faint when missed, dashed while today is open.
private struct LaneSegment: View {
    var mark: Insights.Mark?
    var color: Color
    var selected: Bool

    var body: some View {
        Group {
            switch mark {
            case .met: Capsule().fill(color)
            case .missed: Capsule().fill(color.opacity(0.22))
            case .pending: Capsule().strokeBorder(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
            case .noData: Capsule().fill(Palette.track)
            case nil: Capsule().strokeBorder(Palette.stroke, lineWidth: 1)
            }
        }
        .frame(height: 10)
        .frame(maxWidth: .infinity)
    }
}

// MARK: Day

/// The picked day: its night, movement and food, with the same one-tap actions as the widgets.
private struct DayCard: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onToday: () -> Void
    var onDetail: () -> Void
    var onVoice: () -> Void
    var onDishes: () -> Void
    var onWorkout: () -> Void

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    Text(isToday ? "Logged today" : day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.system(size: 15, weight: .semibold))
                        .contentTransition(.opacity)
                    Spacer()
                    if !isToday {
                        Button("Back to today", action: onToday)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.sleep)
                    }
                    Button(action: onDetail) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Palette.card))
                    }
                    .accessibilityLabel("Everything logged that day")
                }
                sleep
                Divider().overlay(Palette.stroke)
                move
                Divider().overlay(Palette.stroke)
                food
            }
        }
    }

    private var sleep: some View {
        let known = state.sleepHours(for: day)
        let source: String = switch state.sleepSource(for: day) {
        case .saved: "adjusted by you"
        case .measured: "Apple Health"
        case .assumed: "your usual night"
        }
        return row(.sleep, value: Coach.formatHours(known > 0 ? known : state.usualSleepHours),
                   detail: (isToday ? "Last night · " : "Night before · ") + source) {
            pill("−30m", color: Palette.sleep) { state.adjustSleep(on: day, by: -30) }
            pill("+30m", color: Palette.sleep) { state.adjustSleep(on: day, by: 30) }
        }
    }

    private var move: some View {
        let presets = Array(state.activityPresets.prefix(2))
        let steps = Int(state.stepsHistory.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0)
        let minutes = state.workoutMinutes(on: day)
        return row(.move, value: "\(steps.formatted()) steps",
                   detail: "of \(state.plan.steps.formatted())" + (minutes > 0 ? " · \(minutes) min" : "")) {
            if presets.isEmpty {
                pill("Log workout", color: Palette.steps, action: onWorkout)
            } else {
                ForEach(presets) { preset in
                    let done = state.presetDone(preset, on: day)
                    Button { state.togglePreset(preset, on: day) } label: {
                        HStack(spacing: 4) {
                            if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                            Text(preset.shortTitle)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .foregroundStyle(done ? .white : Palette.steps)
                        .background(Capsule().fill(done ? Palette.steps : Palette.steps.opacity(0.12)))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(preset.title)
                    .accessibilityValue(done ? "Done" : "Not done")
                }
            }
        }
    }

    private var food: some View {
        let meals = state.meals(on: day)
        let kcal = meals.reduce(0) { $0 + $1.calories }
        return row(.food, value: "\(kcal.formatted()) kcal",
                   detail: "of \(state.plan.calories.formatted())" + (meals.isEmpty ? "" : " · \(meals.count) meal\(meals.count == 1 ? "" : "s")")) {
            Button(action: onVoice) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Palette.food))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Dictate what you ate")
            pill("My dishes", color: Palette.food, action: onDishes)
        }
    }

    private func row<Trailing: View>(_ p: Pillar, value: String, detail: String,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Image(systemName: p.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(p.color)
                .frame(width: 32, height: 32)
                .background(Circle().fill(p.color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.system(size: 16, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.numericText())
                Text(detail).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) { trailing() }
        }
        .animation(.smooth, value: value)
    }

    private func pill(_ text: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .foregroundStyle(color)
                .background(Capsule().fill(color.opacity(0.12)))
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: Now

/// Today's Vita Score next to the one thing to do next. Tapping it starts that thing (log a meal, a workout).
private struct NowCard: View {
    var score: VitaScore
    var delta: Int?
    var next: Suggestion?
    var onAction: (Suggestion.Kind) -> Void

    var body: some View {
        Card(padding: 16) {
            HStack(spacing: 16) {
                VStack(spacing: 6) {
                    ScoreDial(score: score.total, lineWidth: 9, fontSize: 28)
                        .frame(width: 84, height: 84)
                    if let delta { DeltaBadge(delta: delta) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Vita Score \(score.total)" + (delta.map { ", \($0 >= 0 ? "up" : "down") \(abs($0)) on your week" } ?? ""))

                VStack(alignment: .leading, spacing: 5) {
                    Text("NEXT UP").font(.system(size: 11, weight: .semibold)).tracking(1).foregroundStyle(Palette.secondary)
                    if let next {
                        Button { onAction(next.kind) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(next.title, systemImage: next.symbol)
                                    .font(.system(size: 16, weight: .bold))
                                    .labelStyle(NextLabelStyle(color: next.color))
                                    .lineLimit(2)
                                Text(next.detail)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Palette.secondary)
                                    .lineLimit(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .multilineTextAlignment(.leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityIdentifier("next-up")
                    } else {
                        Text("You're on track").font(.system(size: 16, weight: .bold))
                        Text(score.hint).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Palette.ink)
        }
    }
}

private struct NextLabelStyle: LabelStyle {
    var color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon.font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
            configuration.title
        }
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
                change("figure.walk", "Steps", normal.steps.formatted(), busy.steps.formatted(), normal.steps != busy.steps)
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
