import SwiftUI

/// Home: this week as date circles over three lanes (sleep, move, food), then the picked day with quick actions.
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
        let isToday = cal.isDateInToday(selected)

        NavigationStack {
            ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        header.id("top")

                        WeekCard(days: week, marks: marks, selected: selected,
                                 tally: Insights.week(days, containing: week.first ?? now, goals: goals, today: now, calendar: cal),
                                 workoutGoal: goals.weeklyWorkoutMinutes,
                                 canGoForward: weekOffset < 0,
                                 onPrevious: { moveWeek(-1) }, onNext: { moveWeek(1) },
                                 onSelect: { selected = cal.startOfDay(for: $0) })

                        HStack(alignment: .firstTextBaseline) {
                            Text(isToday ? "Today" : selected.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                .font(.system(size: 20, weight: .bold))
                                .contentTransition(.opacity)
                            Spacer()
                            if !isToday {
                                Button("Back to today") { goToToday() }
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Palette.sleep)
                            }
                            Button { detailDay = SelectedDay(date: selected) } label: {
                                Image(systemName: "list.bullet")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.ink)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(Palette.card))
                            }
                            .accessibilityLabel("Everything logged that day")
                        }
                        .padding(.top, 4)

                        DayCard(day: selected,
                                onVoice: { voiceType = nil; showVoiceLog = true },
                                onDishes: { showFoodLog = true },
                                onWorkout: { showWorkoutLog = true })
                    }
                    .padding(.horizontal, 20)
                    .foregroundStyle(Palette.ink)
                    .animation(.smooth(duration: 0.25), value: selected)
            }
            .scrollBounceBehavior(.basedOnSize)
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

    private var weekTitle: String {
        switch weekOffset {
        case 0: "This week"
        case -1: "Last week"
        default: "\(-weekOffset) weeks ago"
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selected.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                Text(weekTitle).font(.system(size: 34, weight: .bold))
                    .contentTransition(.opacity)
                if state.focusSleep {
                    Text("Lighter goals, more sleep")
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(Palette.sleep)
                }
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
    var onVoice: () -> Void
    var onDishes: () -> Void
    var onWorkout: () -> Void

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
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
            pill("−30 min", color: Palette.sleep) { state.adjustSleep(on: day, by: -30) }
            pill("+30 min", color: Palette.sleep) { state.adjustSleep(on: day, by: 30) }
        }
    }

    private var move: some View {
        let presets = Array(state.activityPresets.prefix(2))
        let walked = Int(state.walkHistory.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0)
        let minutes = state.workoutMinutes(on: day)
        return row(.move, value: formatMeters(walked),
                   detail: "of \(formatMeters(state.plan.walkMeters))" + (minutes > 0 ? " · \(minutes) min" : "")) {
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
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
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
                // Dictation is an AI feature; without it the sheet opens for typing.
                Label(state.aiUnlocked ? "Dictate" : "Log food", systemImage: state.aiUnlocked ? "mic.fill" : "square.and.pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .foregroundStyle(.white)
                    .background(Capsule().fill(Palette.food))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(state.aiUnlocked ? "Dictate what you ate" : "Log what you ate")
            pill("My dishes", color: Palette.food, action: onDishes)
        }
    }

    /// The value and its detail, with the actions full width underneath.
    private func row<Trailing: View>(_ p: Pillar, value: String, detail: String,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: p.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(p.color)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(p.color.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(value).font(.system(size: 17, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .contentTransition(.numericText())
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) { trailing() }
        }
        .animation(.smooth, value: value)
    }

    private func pill(_ text: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .foregroundStyle(color)
                .background(Capsule().fill(color.opacity(0.12)))
        }
        .buttonStyle(PressableStyle())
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
