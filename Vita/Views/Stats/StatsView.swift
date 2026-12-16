import Charts
import SwiftUI

/// Stats: each area week by week (or month by month), against your goal and your usual.
struct StatsView: View {
    @Environment(AppState.self) private var state
    @State private var unit: Insights.PeriodUnit = .week

    var body: some View {
        let days = state.daySummaries()
        let goals = state.insightGoals
        let now = Date.now
        let periods = Insights.periods(days, unit: unit, count: unit == .week ? 8 : 6, goals: goals, today: now)
        let hasData = days.filter { $0.score != nil }.count >= 7

        let interval = Calendar.vita.dateInterval(of: unit == .week ? .weekOfYear : .month, for: now)

        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        StatsHeader(unit: $unit, interval: interval)

                        if hasData {
                            StatsOverviewCard(periods: periods, unit: unit, goals: goals) { section in
                                withAnimation(.smooth) { proxy.scrollTo(section, anchor: .top) }
                            }
                            .padding(.top, 4)

                            ForEach(StatsSection.allCases) { section in
                                StatsSectionHeader(section: section).id(section)
                                ForEach(section.areas) { area in
                                    NavigationLink { AreaHistoryView(area: area) } label: {
                                        TrendCard(area: area, periods: periods, unit: unit, goals: goals)
                                    }
                                    .buttonStyle(PressableStyle())
                                    .accessibilityIdentifier("trend-\(area.rawValue)")
                                }
                                switch section {
                                case .rest:
                                    let patterns = Insights.sleepPatterns(days, goals: goals, today: now)
                                    if !patterns.isEmpty { PatternsCard(lines: patterns) }
                                case .movement:
                                    EmptyView()
                                case .nutrition:
                                    TopDishesCard(interval: interval, unit: unit)
                                }
                            }
                        } else {
                            EmptyInsightsCard()
                        }
                        Color.clear.frame(height: 90)
                    }
                    .padding(.horizontal, 20)
                    .foregroundStyle(Palette.ink)
                }
            }
            .background(Palette.background)
            .safeAreaInset(edge: .top, spacing: 0) { StatusBarShield() }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

// MARK: Areas

enum TrendArea: String, CaseIterable, Identifiable {
    case sleep, walking, workouts, food

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .walking: "Walking"
        case .workouts: "Workouts"
        case .food: "Food"
        }
    }

    /// What the trend card measures; the section above it already says the area.
    var metricTitle: String {
        switch self {
        case .sleep: "Sleep"
        case .walking: "Walking"
        case .workouts: "Workouts"
        case .food: "Calories"
        }
    }

    var section: StatsSection {
        switch self {
        case .sleep: .rest
        case .walking, .workouts: .movement
        case .food: .nutrition
        }
    }

    struct Delta {
        /// "▲ 1.6 km more than usual"
        var text: String
        /// "▲ 1.6 km"
        var short: String
        var tone: Color
    }

    /// How the current value compares with your usual; nil when there's no usual yet.
    func delta(current: Double, usual: Double?, goal: Double) -> Delta? {
        guard let usual else { return nil }
        let diff = current - usual
        if abs(diff) < threshold { return Delta(text: "About your usual", short: "About usual", tone: Palette.secondary) }
        // Food is better when closer to the goal; everything else when higher.
        let better = self == .food ? abs(current - goal) < abs(usual - goal) : diff > 0
        let amount: String = switch self {
        case .sleep: Insights.formatDuration(minutes: Int((abs(diff) * 60).rounded()))
        case .walking: formatKm(abs(diff))
        case .workouts: "\(Int(abs(diff).rounded())) min"
        case .food: "\(Int(abs(diff).rounded()).formatted()) kcal"
        }
        let arrow = diff > 0 ? "▲" : "▼"
        return Delta(text: "\(arrow) \(amount) \(diff > 0 ? "more" : "less") than usual",
                     short: "\(arrow) \(amount)", tone: better ? Palette.steps : Palette.protein)
    }

    var symbol: String {
        switch self {
        case .sleep: "moon.fill"
        case .walking: "figure.walk"
        case .workouts: "dumbbell.fill"
        case .food: "fork.knife"
        }
    }

    var color: Color {
        switch self {
        case .sleep: Palette.sleep
        case .walking, .workouts: Palette.steps
        case .food: Palette.food
        }
    }

    /// What one point on the line is.
    var caption: String {
        switch self {
        case .sleep: "avg a night"
        case .walking: "avg a day"
        case .workouts: "min a week"
        case .food: "avg kcal a day"
        }
    }

    func value(_ p: Insights.Period) -> Double? {
        switch self {
        case .sleep: p.sleepAverage
        case .walking: p.walkMetersAverage.map { $0 / 1000 }
        case .workouts: Double(p.workoutMinutesPerWeek)
        case .food: p.caloriesAverage
        }
    }

    func goal(_ g: InsightGoals) -> Double {
        switch self {
        case .sleep: g.sleepHours
        case .walking: Double(g.walkMeters) / 1000
        case .workouts: Double(g.weeklyWorkoutMinutes)
        case .food: Double(g.calories)
        }
    }

    func format(_ v: Double) -> String {
        switch self {
        case .sleep: Coach.formatHours(v)
        case .walking: formatKm(v)
        case .workouts: "\(Int(v.rounded())) min"
        case .food: "\(Int(v.rounded()).formatted()) kcal"
        }
    }

    /// The day mark this area reads in the week grid.
    func mark(_ m: Insights.DayMarks) -> Insights.Mark {
        switch self {
        case .sleep: m.sleep
        case .walking, .workouts: m.move
        case .food: m.food
        }
    }

    /// Smallest difference worth calling out.
    var threshold: Double {
        switch self {
        case .sleep: 10.0 / 60
        case .walking: 0.25
        case .workouts: 15
        case .food: 100
        }
    }

    /// "4 of 6 nights on goal" for the current period.
    func consistency(_ p: Insights.Period) -> String? {
        switch self {
        case .sleep: p.nights == 0 ? nil : "\(p.nightsOnGoal) of \(p.nights) nights on goal"
        case .walking: p.walkDays == 0 ? nil : "\(p.walkDaysOnGoal) of \(p.walkDays) days on goal"
        case .workouts: nil
        case .food: p.foodDays == 0 ? nil : "\(p.foodDaysOnTarget) of \(p.foodDays) days on target"
        }
    }
}

// MARK: Card

private struct TrendCard: View {
    var area: TrendArea
    var periods: [Insights.Period]
    var unit: Insights.PeriodUnit
    var goals: InsightGoals

    private struct Point: Identifiable {
        var id: Int
        var label: String
        var value: Double
        var isCurrent: Bool
    }

    var body: some View {
        let points = periods.enumerated().compactMap { i, p in
            area.value(p).map { Point(id: i, label: label(p.start), value: $0, isCurrent: p.isCurrent) }
        }
        let current = periods.last.flatMap(area.value)
        let usual = Insights.usual(periods, area.value)
        let goal = area.goal(goals)

        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(area.metricTitle, systemImage: area.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(area.color)
                    Spacer()
                    Text(area.caption).font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
                }

                if let current {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(area.format(current)).font(.system(size: 26, weight: .bold, design: .rounded))
                        Text(unit == .week ? "this week" : "this month").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    }
                    comparison(current: current, usual: usual, goal: goal)
                    if let line = periods.last.flatMap(area.consistency) {
                        Text(line).font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                    }
                } else {
                    Text("Nothing logged \(unit == .week ? "this week" : "this month") yet")
                        .font(.system(size: 14)).foregroundStyle(Palette.secondary)
                }

                if points.count >= 2 {
                    chart(points, goal: goal, usual: usual)
                    legend
                }
            }
            .foregroundStyle(Palette.ink)
        }
    }

    private func label(_ start: Date) -> String {
        unit == .week ? start.formatted(.dateTime.month(.abbreviated).day()) : start.formatted(.dateTime.month(.abbreviated))
    }

    @ViewBuilder
    private func comparison(current: Double, usual: Double?, goal: Double) -> some View {
        if let delta = area.delta(current: current, usual: usual, goal: goal) {
            Text(delta.text).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(delta.tone)
        }
    }

    private func chart(_ points: [Point], goal: Double, usual: Double?) -> some View {
        let values = points.map(\.value) + [goal] + (usual.map { [$0] } ?? []) + (area == .food ? [goal * 0.9, goal * 1.1] : [])
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let pad = max((hi - lo) * 0.15, area.threshold)
        let labels = points.map(\.label)
        let shown = labels.enumerated().filter { $0.offset % (labels.count > 6 ? 2 : 1) == (labels.count - 1) % (labels.count > 6 ? 2 : 1) }.map(\.element)
        return Chart {
            if area == .food, let first = labels.first, let last = labels.last {
                RectangleMark(xStart: .value("Period", first), xEnd: .value("Period", last),
                              yStart: .value("Low", goal * 0.9), yEnd: .value("High", goal * 1.1))
                    .foregroundStyle(area.color.opacity(0.08))
            }
            RuleMark(y: .value("Goal", goal))
                .foregroundStyle(area.color.opacity(0.55))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            if let usual {
                RuleMark(y: .value("Usual", usual))
                    .foregroundStyle(Palette.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            ForEach(points) { p in
                LineMark(x: .value("Period", p.label), y: .value(area.title, p.value))
                    .foregroundStyle(area.color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Period", p.label), y: .value(area.title, p.value))
                    .symbol {
                        Circle()
                            .fill(p.isCurrent ? Palette.surface : area.color)
                            .overlay(Circle().stroke(area.color, lineWidth: 2))
                            .frame(width: p.isCurrent ? 11 : 7, height: p.isCurrent ? 11 : 7)
                    }
            }
        }
        .chartXScale(domain: labels)
        .chartYScale(domain: max(lo - pad, 0)...(hi + pad))
        .chartXAxis {
            AxisMarks(values: shown) { _ in
                AxisValueLabel().font(.system(size: 10))
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 120)
        .animation(.smooth, value: unit)
    }

    private var legend: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                Rectangle().fill(area.color.opacity(0.6)).frame(width: 14, height: 1.5)
                Text(area == .food ? "goal ±10%" : "goal")
            }
            HStack(spacing: 5) {
                Rectangle().fill(Palette.secondary.opacity(0.6)).frame(width: 14, height: 1.5)
                Text("your usual")
            }
            HStack(spacing: 5) {
                Circle().stroke(area.color, lineWidth: 2).frame(width: 8, height: 8)
                Text(unit == .week ? "this week, so far" : "this month, so far")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.secondary)
    }
}

// MARK: History

/// One area going back in time: each row is a week, each square a day, like the lanes on Home.
private struct AreaHistoryView: View {
    @Environment(AppState.self) private var state
    var area: TrendArea
    @State private var detailDay: Date?

    var body: some View {
        let cal = Calendar.vita
        let days = state.daySummaries()
        let marks = state.dayMarks(days)
        let today = cal.startOfDay(for: .now)
        let weeks: [Date] = {
            guard let start = cal.dateInterval(of: .weekOfYear, for: .now)?.start else { return [] }
            let first = days.first.map { cal.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date } ?? start
            return (0..<26).compactMap { cal.date(byAdding: .weekOfYear, value: -$0, to: start) }.filter { $0 >= first }
        }()
        let minutes = Dictionary(days.map { (cal.startOfDay(for: $0.date), $0.workoutMinutes) }, uniquingKeysWith: { $1 })

        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(area == .workouts || area == .walking
                     ? "Each square is a day you hit your walking goal or worked out."
                     : area == .sleep ? "Each square is a night within 15 min of your sleep goal."
                     : "Each square is a day within 10% of your calories.")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    .padding(.bottom, 6)

                HStack(spacing: 8) {
                    Color.clear.frame(width: 62, height: 1)
                    HStack(spacing: 4) {
                        ForEach(Array("MTWTFSS".enumerated()), id: \.offset) { _, c in
                            Text(String(c)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    Color.clear.frame(width: 44, height: 1)
                }

                ForEach(weeks, id: \.self) { start in
                    let week = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
                    let met = week.filter { day in marks[day].map { area.mark($0) == .met } ?? false }.count
                    let total = week.reduce(0) { $0 + (minutes[$1] ?? 0) }
                    HStack(spacing: 8) {
                        Text(cal.isDate(start, equalTo: .now, toGranularity: .weekOfYear) ? "This week" : start.formatted(.dateTime.month(.abbreviated).day()))
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: 62, alignment: .leading)
                        HStack(spacing: 4) {
                            ForEach(week, id: \.self) { day in
                                let future = day > today
                                let mark: Insights.Mark? = future ? nil : marks[day].map(area.mark) ?? .noData
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(fill(mark))
                                    .overlay {
                                        if mark == .pending {
                                            RoundedRectangle(cornerRadius: 4).strokeBorder(area.color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                                        }
                                    }
                                    .frame(height: 18)
                                    .frame(maxWidth: .infinity)
                                    .onTapGesture { if !future { detailDay = day } }
                            }
                        }
                        Text(area == .workouts ? "\(total) min" : "\(met)/7")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
                Color.clear.frame(height: 90)
            }
            .padding(.horizontal, 20)
        }
        .background(Palette.background)
        .navigationTitle(area.title)
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: Binding(get: { detailDay.map(HistoryDay.init) }, set: { detailDay = $0?.date })) { DayDetailView(day: $0.date) }
    }

    private func fill(_ mark: Insights.Mark?) -> Color {
        switch mark {
        case .met: area.color
        case .missed: area.color.opacity(0.2)
        case .noData: Palette.track
        case .pending, nil: .clear
        }
    }
}

private struct HistoryDay: Identifiable {
    var date: Date
    var id: Date { date }
}

// MARK: Shared pieces

private struct CardTitle: View {
    var title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 13)).foregroundStyle(Palette.secondary) }
        }
    }
}

private struct PatternsCard: View {
    var lines: [String]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "How sleep shapes your day", trailing: "30 days")
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "moon.zzz.fill").font(.system(size: 12)).foregroundStyle(Palette.sleep)
                        Text(line).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

private struct EmptyInsightsCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.card))
            Text("Your insights start here").font(.system(size: 17, weight: .bold))
            Text("Log meals, sleep and workouts for a couple of weeks. Here you'll see whether each one is going up or down compared with your usual.")
                .font(.system(size: 14)).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.card))
    }
}

