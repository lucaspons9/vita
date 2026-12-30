import SwiftUI
import UniformTypeIdentifiers

/// Home: pick a day in the week strip and everything below is about it. On top, the hero sums the day up; under it
/// the Body, Sleep, Activity and Food cards, which you can drag into your own order. The arrows (or a swipe) go to
/// past weeks.
struct TodayView: View {
    @Environment(AppState.self) private var state
    @State private var showVoiceLog = false
    @State private var voiceType: MealType?
    @State private var showWorkoutLog = false
    @State private var showFocus = false
    @State private var showCoach = false
    @State private var showRecovery = false
    @State private var modifyingWalk: DetectedWalk?
    @State private var detailDay: SelectedDay?
    @State private var dragging: HomeCardKind?
    /// 0 is this week, -1 last week…
    @State private var weekOffset = 0
    /// The day the page shows.
    @State private var selected = Calendar.vita.startOfDay(for: .now)
    @State private var lastActive = Date.now
    @AppStorage(HomeCardKind.key, store: AppGroup.defaults) private var homeOrder = ""
    @Environment(\.scenePhase) private var scenePhase

    private var cal: Calendar { .vita }

    var body: some View {
        let marks = state.dayMarks(state.daySummaries())
        let week = weekDays
        // Without the band there is no Body card.
        let cards = HomeCardKind.order(homeOrder).filter { $0 != .body || state.bandPaired }

        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    titleRow
                        .padding(.top, 10)

                    if cal.isDateInToday(selected), let walk = state.walkSuggestion {
                        FoundWalkCard(walk: walk, onModify: { modifyingWalk = walk })
                            .padding(.top, 10)
                    }

                    HStack(spacing: 0) {
                        arrow("chevron.left", label: "Previous week") { moveWeek(-1) }
                        WeekStrip(days: week, marks: marks, selected: selected,
                                  canGoForward: weekOffset < 0,
                                  onSelect: { selected = cal.startOfDay(for: $0) },
                                  onMoveWeek: moveWeek)
                        arrow("chevron.right", label: "Next week") { moveWeek(1) }
                            .disabled(weekOffset == 0)
                            .opacity(weekOffset == 0 ? 0.25 : 1)
                    }
                    // The arrows sit in the screen margin, so the days keep their width.
                    .padding(.horizontal, -14)
                    .padding(.top, 6)

                    VStack(spacing: 14) {
                        HomeHero(day: selected, onCoach: { showCoach = true }, onRecovery: { showRecovery = true })
                        ForEach(cards) { card in
                            cardView(card)
                                .onDrag {
                                    dragging = card
                                    return NSItemProvider(object: card.rawValue as NSString)
                                }
                                .onDrop(of: [.plainText], delegate: HomeCardDrop(card: card, dragging: $dragging, order: $homeOrder))
                                .accessibilityAction(named: "Move up") { move(card, by: -1, in: cards) }
                                .accessibilityAction(named: "Move down") { move(card, by: 1, in: cards) }
                        }
                        if !state.bandPaired {
                            connectBand
                        }
                    }
                    .padding(.top, 14)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .foregroundStyle(Palette.ink)
                .animation(.smooth(duration: 0.25), value: selected)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Palette.homeBackground)
            .safeAreaInset(edge: .top, spacing: 0) { StatusBarShield(color: Palette.homeBackground) }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showVoiceLog) { VoiceLogSheet(initialType: voiceType, day: selected) }
            .sheet(isPresented: $showWorkoutLog) { WorkoutLogSheet(day: selected).workoutSheetStyle() }
            .sheet(item: $modifyingWalk) { WorkoutLogSheet(found: $0).workoutSheetStyle() }
            .sheet(isPresented: $showFocus) { FocusSheet().presentationDetents([.fraction(0.75), .large]) }
            .sheet(isPresented: $showCoach) { CoachChatView() }
            .sheet(isPresented: $showRecovery) { RecoverySheet(day: selected) }
            .sheet(item: $detailDay) { DayDetailView(day: $0.date) }
            .onChange(of: state.pendingVoiceLog) { _, _ in openRequestedVoiceLog() }
            .onAppear { openRequestedVoiceLog(); openRequestedWorkoutLog() }
            .onChange(of: state.pendingWorkoutLog) { _, _ in openRequestedWorkoutLog() }
            .sensoryFeedback(.selection, trigger: selected)
            .sensoryFeedback(.impact(weight: .light), trigger: homeOrder)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                // Coming back on a new day: start from today again.
                if !cal.isDate(lastActive, inSameDayAs: .now) { goToToday() }
                lastActive = .now
                state.reloadShared()
                await state.refreshHealth()
                // Its own task: leaving Home must not cut a sync halfway.
                Task { await state.syncBand() }
            }
        }
    }

    @ViewBuilder
    private func cardView(_ card: HomeCardKind) -> some View {
        switch card {
        case .body: BodyCard(day: selected)
        case .sleep: SleepCard(day: selected)
        case .activity: ActivityCard(day: selected, onWorkout: { showWorkoutLog = true })
        case .food: FoodCard(day: selected, onVoice: { voiceType = nil; showVoiceLog = true })
        }
    }

    /// The same as dragging, for VoiceOver.
    private func move(_ card: HomeCardKind, by step: Int, in cards: [HomeCardKind]) {
        guard let index = cards.firstIndex(of: card), cards.indices.contains(index + step) else { return }
        withAnimation(.snappy) { homeOrder = HomeCardKind.moving(card, to: cards[index + step], in: homeOrder) }
    }

    private var connectBand: some View {
        NavigationLink {
            BandDeviceView()
        } label: {
            HStack(spacing: 8) {
                BandGlyph(height: 17)
                Text("Connect your band")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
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

    /// The day on show: "Today", or its date when another day is picked. Busy week on the right.
    private var titleRow: some View {
        let isToday = cal.isDateInToday(selected)
        return HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(isToday ? "Today" : selected.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.system(size: 32, weight: .bold))
                    .contentTransition(.opacity)
                if isToday {
                    Text(selected.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if !isToday {
                Button("Back to today") { goToToday() }
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: 44)
            }
            Button { detailDay = SelectedDay(date: selected) } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Palette.homeCard))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Everything logged that day")
            Button { showFocus = true } label: {
                Image(systemName: state.focusSleep ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(state.focusSleep ? .white : Palette.ink)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(state.focusSleep ? Palette.sleep : Palette.homeCard))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Busy week")
            .accessibilityValue(state.focusSleep ? "On: lighter goals, more sleep" : "Off")
            BandButton()
        }
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 30, height: 64)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }
}

private struct SelectedDay: Identifiable {
    let date: Date
    var id: Date { date }
}

private enum Pillar: CaseIterable {
    case food, sleep, move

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

/// Seven days to pick from, each with three dots (food, sleep, movement): bright when the goal was
/// met, faint when missed, half while today is still open. Swipe for other weeks.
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
        HStack(spacing: 2) {
            ForEach(Array(days.enumerated()), id: \.element) { index, day in
                let isToday = cal.isDate(day, inSameDayAs: today)
                let isSelected = cal.isDate(day, inSameDayAs: selected)
                let isFuture = cal.startOfDay(for: day) > today
                let m = marks[cal.startOfDay(for: day)]
                Button { onSelect(day) } label: {
                    VStack(spacing: 3) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isSelected ? Palette.onInk.opacity(0.65) : Palette.secondary)
                        Text("\(cal.component(.day, from: day))")
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? Palette.onInk : Palette.ink)
                        HStack(spacing: 3) {
                            ForEach(Pillar.allCases, id: \.self) { p in
                                Circle()
                                    .fill(dot(isFuture ? nil : p.mark(m), p.color, isSelected: isSelected))
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 64)
                    .background(RoundedRectangle(cornerRadius: 14).fill(isSelected ? Palette.ink : .clear))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(isToday && !isSelected ? Palette.ink.opacity(0.35) : .clear, lineWidth: 1))
                    .opacity(isFuture ? 0.35 : 1)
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
    }

    private func dot(_ mark: Insights.Mark?, _ color: Color, isSelected: Bool) -> Color {
        switch mark {
        case .met: color
        case .missed: color.opacity(0.3)
        case .pending: color.opacity(0.55)
        case .noData, nil: isSelected ? Palette.onInk.opacity(0.25) : Palette.track
        }
    }

    private func label(_ day: Date, _ m: Insights.DayMarks?, isFuture: Bool) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day())
        guard !isFuture, let m else { return date }
        return "\(date). Food \(m.food.spoken), sleep \(m.sleep.spoken), movement \(m.move.spoken)"
    }
}

// MARK: Found walk

/// "Was this a workout?": a long walk or run Health saw that isn't logged. Save it as it is, change it first,
/// or close it.
private struct FoundWalkCard: View {
    @Environment(AppState.self) private var state
    var walk: DetectedWalk
    var onModify: () -> Void

    var body: some View {
        let kind = walk.looksLike
        let day = Calendar.current.isDateInToday(walk.interval.start) ? "Today" : "Yesterday"
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.steps)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.steps.opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Was this a workout?")
                        .font(.system(size: 17, weight: .semibold))
                    Text("\(kind.title) · \(day) \(walk.interval.start.formatted(time))–\(walk.interval.end.formatted(time))\n\(walk.minutes) min · about \((Int(walk.meters / 1000 * Double(Plan.stepsPerKm) / 100) * 100).formatted()) steps")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                Button { state.answerWalk(walk) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Palette.homeBackground))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Dismiss")
                // The tap area reaches into the card's padding.
                .padding(.top, -10)
                .padding(.trailing, -10)
            }
            HStack(spacing: 8) {
                CardButton(text: "Save", symbol: "checkmark", color: Palette.steps, filled: true) {
                    state.saveWalk(walk, as: kind)
                }
                CardButton(text: "Modify", symbol: "pencil", color: Palette.steps, action: onModify)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20).fill(Palette.homeCard))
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
                change("figure.walk", "Steps", normal.stepGoal.formatted(), busy.stepGoal.formatted(), normal.stepGoal != busy.stepGoal)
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
