import SwiftUI

/// Home: this week (Monday to Sunday) day by day, today with quick actions, then the month.
struct TodayView: View {
    @Environment(AppState.self) private var state
    @State private var showVoiceLog = false
    @State private var showFoodLog = false
    @State private var voiceType: MealType?
    @State private var showWorkoutLog = false
    @State private var selectedDay: SelectedDay?
    @State private var calendarSelection: Date?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let days = state.daySummaries()
        let goals = state.insightGoals
        let now = Date.now
        let cal = Calendar.vita
        let marks = state.dayMarks(days)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header

                    if cal.component(.weekday, from: now) == 2,
                       let lastWeek = cal.date(byAdding: .day, value: -7, to: now) {
                        LastWeekLine(tally: Insights.week(days, containing: lastWeek, goals: goals, today: now, calendar: cal),
                                     workoutGoal: goals.weeklyWorkoutMinutes)
                    }

                    WeekCard(days: state.weekDays, marks: marks,
                             tally: Insights.week(days, containing: now, goals: goals, today: now, calendar: cal),
                             workoutGoal: goals.weeklyWorkoutMinutes) { selectedDay = SelectedDay(date: $0) }

                    SectionTitle(text: "Today")
                    TodayCard(onVoice: { voiceType = nil; showVoiceLog = true },
                              onDishes: { showFoodLog = true },
                              onWorkout: { showWorkoutLog = true })

                    SectionTitle(text: "This month")
                    MonthCalendarView(selection: $calendarSelection,
                                      marksFor: { marks[cal.startOfDay(for: $0)] },
                                      earliest: days.first?.date ?? now,
                                      onSelectDay: { selectedDay = SelectedDay(date: $0) })
                    if let bw = Insights.bestAndWorst(days, goals: goals, today: now) {
                        BestWorstCard(best: bw.best, worst: bw.worst, marks: marks) { selectedDay = SelectedDay(date: $0) }
                    }
                    Color.clear.frame(height: 90)
                }
                .padding(.horizontal, 20)
                .foregroundStyle(Palette.ink)
            }
            .background(Color.white)
            .safeAreaInset(edge: .top, spacing: 0) { StatusBarShield() }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showVoiceLog) { VoiceLogSheet(initialType: voiceType) }
            .sheet(isPresented: $showFoodLog) { FoodLogSheet() }
            .onChange(of: state.pendingVoiceLog) { _, _ in openRequestedVoiceLog() }
            .onAppear { openRequestedVoiceLog(); openRequestedWorkoutLog() }
            .onChange(of: state.pendingWorkoutLog) { _, _ in openRequestedWorkoutLog() }
            .sheet(isPresented: $showWorkoutLog) { WorkoutLogSheet().workoutSheetStyle() }
            .sheet(item: $selectedDay) { DayDetailView(day: $0.date) }
            .sensoryFeedback(.selection, trigger: selectedDay?.date) { _, new in new != nil }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await state.askForWorkoutAccessIfNeeded()
                state.reloadShared()
                await state.refreshHealth()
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
        VStack(alignment: .leading, spacing: 2) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month()))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.secondary)
            Text("This week").font(.system(size: 34, weight: .bold))
            if state.focusSleep {
                Text("Busy period: sleep first, other goals softened")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.sleep)
            }
        }
        .padding(.top, 12)
    }
}

private struct SelectedDay: Identifiable {
    let date: Date
    var id: Date { date }
}

private struct SectionTitle: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 20, weight: .bold)).padding(.top, 8)
    }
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

/// Monday to Sunday, one column per day and one row of dots each for sleep, move and food.
private struct WeekCard: View {
    var days: [Date]
    var marks: [Date: Insights.DayMarks]
    var tally: Insights.WeekTally
    var workoutGoal: Int
    var onSelect: (Date) -> Void

    private let headerHeight: CGFloat = 40
    private let rowHeight: CGFloat = 24

    var body: some View {
        let cal = Calendar.vita
        let today = cal.startOfDay(for: .now)
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: headerHeight)
                        ForEach(Pillar.allCases, id: \.self) { p in
                            Image(systemName: p.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(p.color)
                                .frame(height: rowHeight)
                        }
                    }
                    .frame(width: 24)
                    .padding(.vertical, 6)

                    ForEach(days, id: \.self) { day in
                        let isToday = cal.isDate(day, inSameDayAs: today)
                        let isFuture = cal.startOfDay(for: day) > today
                        let m = marks[cal.startOfDay(for: day)]
                        Button { onSelect(day) } label: {
                            VStack(spacing: 0) {
                                VStack(spacing: 1) {
                                    Text(day.formatted(.dateTime.weekday(.narrow)))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(isToday ? Palette.ink : Palette.secondary)
                                    Text("\(cal.component(.day, from: day))")
                                        .font(.system(size: 15, weight: isToday ? .bold : .medium, design: .rounded))
                                        .foregroundStyle(isFuture ? Palette.secondary.opacity(0.6) : Palette.ink)
                                }
                                .frame(height: headerHeight)
                                ForEach(Pillar.allCases, id: \.self) { p in
                                    MarkDot(mark: isFuture ? nil : p.mark(m) ?? .noData, color: p.color, size: 11)
                                        .frame(height: rowHeight)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 12).fill(isToday ? Palette.card : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(isFuture)
                        .accessibilityLabel(label(day, m, isFuture: isFuture))
                    }

                    VStack(alignment: .trailing, spacing: 0) {
                        Color.clear.frame(height: headerHeight)
                        ForEach(Pillar.allCases, id: \.self) { p in
                            let t = p.tally(tally)
                            Text(t.of == 0 ? "–" : "\(t.met)/\(t.of)")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(Palette.secondary)
                                .frame(height: rowHeight)
                        }
                    }
                    .frame(width: 34, alignment: .trailing)
                    .padding(.vertical, 6)
                }

                Divider().overlay(Palette.stroke)

                HStack(spacing: 14) {
                    stat(symbol: "dumbbell.fill", color: Palette.steps,
                         text: "\(tally.workoutMinutes) of \(workoutGoal) min")
                    if let avg = tally.sleepAverage {
                        stat(symbol: "moon.fill", color: Palette.sleep, text: "avg \(Coach.formatHours(avg))")
                    }
                    Spacer(minLength: 0)
                }

                Legend()
            }
        }
    }

    private func stat(symbol: String, color: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            Text(text).font(.system(size: 13, weight: .semibold))
        }
    }

    private func label(_ day: Date, _ m: Insights.DayMarks?, isFuture: Bool) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day())
        guard !isFuture, let m else { return date }
        return "\(date). Sleep \(m.sleep.spoken), move \(m.move.spoken), food \(m.food.spoken)"
    }
}

private struct Legend: View {
    var body: some View {
        HStack(spacing: 12) {
            item(.met, "Goal met")
            item(.missed, "Missed")
            item(.pending, "In progress")
            item(.noData, "Not logged")
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.secondary)
        .accessibilityHidden(true)
    }

    private func item(_ mark: Insights.Mark, _ text: String) -> some View {
        HStack(spacing: 4) {
            MarkDot(mark: mark, color: Palette.ink.opacity(0.7), size: 8)
            Text(text).lineLimit(1)
        }
    }
}

/// On Mondays, before the new week has anything in it.
private struct LastWeekLine: View {
    var tally: Insights.WeekTally
    var workoutGoal: Int

    var body: some View {
        Text("Last week: sleep \(tally.sleep.met)/\(tally.sleep.of) · move \(tally.move.met)/\(tally.move.of) · food \(tally.food.met)/\(tally.food.of) · \(tally.workoutMinutes) of \(workoutGoal) workout min")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Today

/// Last night, today's movement and food, with the same one-tap actions as the widgets.
private struct TodayCard: View {
    @Environment(AppState.self) private var state
    var onVoice: () -> Void
    var onDishes: () -> Void
    var onWorkout: () -> Void

    var body: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                sleep
                Divider().overlay(Palette.stroke)
                move
                Divider().overlay(Palette.stroke)
                food
            }
        }
    }

    private var sleep: some View {
        let known = state.lastNightSleep
        let source: String = switch state.sleepSource(for: .now) {
        case .saved: "Adjusted by you"
        case .measured: "From Apple Health"
        case .assumed: "Your usual night"
        }
        return row(.sleep, value: Coach.formatHours(known > 0 ? known : state.usualSleepHours) + " last night",
                   detail: source) {
            HStack(spacing: 6) {
                pill("−30m", color: Palette.sleep) { state.adjustLastNight(by: -30) }
                pill("+30m", color: Palette.sleep) { state.adjustLastNight(by: 30) }
            }
        }
    }

    private var move: some View {
        let presets = Array(state.activityPresets.prefix(2))
        return VStack(alignment: .leading, spacing: 10) {
            row(.move, value: "\(state.stepsToday.formatted()) steps", detail: "of \(state.plan.steps.formatted())") {
                if presets.isEmpty {
                    pill("Log workout", color: Palette.steps, action: onWorkout)
                }
            }
            if !presets.isEmpty {
                HStack(spacing: 8) {
                    ForEach(presets) { preset in
                        let done = state.presetDone(preset)
                        Button { state.togglePreset(preset) } label: {
                            Label(preset.title, systemImage: done ? "checkmark" : preset.kind.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .foregroundStyle(done ? .white : Palette.steps)
                                .background(Capsule().fill(done ? Palette.steps : Palette.steps.opacity(0.12)))
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityValue(done ? "Done today" : "Not done")
                    }
                    Button(action: onWorkout) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Palette.steps)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Palette.steps.opacity(0.12)))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Log another workout")
                }
            }
        }
    }

    private var food: some View {
        let meals = state.todayMeals.count
        return row(.food, value: "\(state.caloriesToday.formatted()) kcal",
                   detail: "of \(state.plan.calories.formatted())" + (meals > 0 ? " · \(meals) meal\(meals == 1 ? "" : "s")" : "")) {
            HStack(spacing: 6) {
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
    }

    private func row<Trailing: View>(_ p: Pillar, value: String, detail: String,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(p.color)
                .frame(width: 34, height: 34)
                .background(Circle().fill(p.color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.system(size: 17, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Palette.secondary).lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 6)
            trailing()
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

// MARK: Month

private struct BestWorstCard: View {
    var best: Insights.DayHighlight
    var worst: Insights.DayHighlight
    var marks: [Date: Insights.DayMarks]
    var onTap: (Date) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                row(label: "Best day", best)
                Divider().overlay(Palette.stroke)
                row(label: "Worst day", worst)
            }
        }
    }

    private func row(label: String, _ h: Insights.DayHighlight) -> some View {
        let m = marks[Calendar.vita.startOfDay(for: h.day.date)]
        return Button { onTap(h.day.date) } label: {
            HStack(spacing: 12) {
                VStack(spacing: 4) {
                    ForEach(Pillar.allCases, id: \.self) { p in MarkDot(mark: p.mark(m), color: p.color, size: 8) }
                }
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.card))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(label) · \(h.day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                        .font(.system(size: 15, weight: .semibold))
                    Text(h.reason).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
            }
            .foregroundStyle(Palette.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}
