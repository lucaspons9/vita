import Charts
import SwiftUI

/// Progress, month over month: is this month better than the last?
struct StatsView: View {
    @Environment(AppState.self) private var state
    @State private var selectedDay: Date?
    @State private var sheetDay: SelectedDay?
    @State private var path: [Insights.Metric] = []

    var body: some View {
        let days = state.daySummaries()
        let today = Date.now
        let report = Insights.monthReport(days, goals: state.insightGoals, today: today)
        let byDay = Dictionary(days.map { (Calendar.current.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { $1 })
        // Brand new until a whole day has been logged.
        let hasHistory = days.contains { $0.score != nil && $0.date < Calendar.current.startOfDay(for: today) }

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if hasHistory {
                        if let score = report.score {
                            HeadlineCard(score: score, report: report)
                        } else {
                            QuietCard(text: report.metrics.isEmpty
                                ? "Nothing logged \(report.current.label(calendar: .current)) yet. Log a meal, sleep or a workout and your progress shows here."
                                : "Log sleep or a meal too to get a daily Vita Score.")
                        }

                        MonthCalendarView(selection: $selectedDay,
                                          scoreFor: { byDay[Calendar.current.startOfDay(for: $0)]?.ratedScore },
                                          earliest: days.first { $0.score != nil }?.date ?? today,
                                          onSelectDay: { sheetDay = SelectedDay(date: $0) })

                        if !report.metrics.isEmpty {
                            ProgressCard(report: report) { path.append($0) }
                        }
                    } else {
                        EmptyInsightsCard()
                    }
                    Color.clear.frame(height: 70)
                }
                .padding(.horizontal, 20)
                .foregroundStyle(Palette.ink)
            }
            .background(Color.white)
            .navigationTitle("Stats")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: Insights.Metric.self) { MetricDetailView(metric: $0) }
            .sheet(item: $sheetDay) { DayDetailView(day: $0.date) }
            .sensoryFeedback(.selection, trigger: sheetDay?.date) { _, new in new != nil }
            .sensoryFeedback(.selection, trigger: path.count) { old, new in new > old }
        }
    }
}

private struct SelectedDay: Identifiable {
    var date: Date
    var id: Date { date }
}

// MARK: Metric display

extension Insights.Metric {
    var title: String {
        switch self {
        case .score: "Vita Score"
        case .sleep: "Sleep"
        case .move: "Move"
        case .steps: "Steps"
        case .food: "Food"
        }
    }

    var caption: String {
        switch self {
        case .score: "Average of days with enough data"
        case .sleep: "Avg per night"
        case .move: "Min per week"
        case .steps: "Avg per day"
        case .food: "Days on target"
        }
    }

    var symbol: String {
        switch self {
        case .score: "sparkles"
        case .sleep: "moon.fill"
        case .move: "figure.run"
        case .steps: "figure.walk"
        case .food: "flame.fill"
        }
    }

    var color: Color {
        switch self {
        case .score: Palette.ink
        case .sleep: Palette.sleep
        case .move, .steps: Palette.steps
        case .food: Palette.food
        }
    }

    func format(_ v: Double) -> String {
        switch self {
        case .score: "\(Int(v.rounded()))"
        case .sleep: Coach.formatHours(v)
        case .move: "\(Int(v.rounded())) min"
        case .steps: Int(v.rounded()).formatted()
        case .food: Int(v.rounded()) == 1 ? "1 day" : "\(Int(v.rounded())) days"
        }
    }

    /// Size of a change, e.g. "20 min", "640", "3 days".
    func formatChange(_ v: Double) -> String {
        let v = abs(v)
        switch self {
        case .score: return "\(Int(v.rounded()))"
        case .sleep: return Insights.formatDuration(minutes: Int((v * 60 / 5).rounded()) * 5)
        case .move: return "\(Int(v.rounded())) min"
        case .steps: return (Int((v / 10).rounded()) * 10).formatted()
        case .food: return Int(v.rounded()) == 1 ? "1 day" : "\(Int(v.rounded())) days"
        }
    }
}

private struct DeltaLabel: View {
    var progress: Insights.Progress
    var suffix = ""

    var body: some View {
        if let trend = progress.trend, let change = progress.change {
            let color = trend == .same ? Palette.secondary : (progress.better == true ? Palette.steps : Palette.protein)
            HStack(spacing: 3) {
                if trend != .same {
                    Image(systemName: trend == .up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .font(.system(size: 8))
                }
                Text(trend == .same ? "Same\(suffix)" : progress.metric.formatChange(change) + suffix)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(color)
        }
    }
}

// MARK: Headline

private struct HeadlineCard: View {
    var score: Insights.Progress
    var report: Insights.MonthReport

    var body: some View {
        let points = score.history.compactMap { m in m.value.map { (m.month, $0) } }
        let cal = Calendar.current
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(report.current.monthName(calendar: cal)) Vita Score")
                            .font(.system(size: 15, weight: .semibold))
                        Text("\(Int(score.current.rounded()))")
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .foregroundStyle(ScoreBand.color(for: Int(score.current.rounded())))
                        if score.previous != nil {
                            DeltaLabel(progress: score, suffix: " vs \(report.previous.monthName(calendar: cal))")
                        } else if let starts = report.comparisonStarts {
                            Text("Comparison starts \(starts.formatted(.dateTime.month(.abbreviated).day()))")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                        }
                    }
                    Spacer(minLength: 12)
                    if points.count >= 2 {
                        Sparkline(points: points).frame(width: 140, height: 76)
                    }
                }
                Text(report.hasComparison
                     ? "\(report.current.label(calendar: cal)) vs \(report.previous.label(calendar: cal))"
                     : report.current.label(calendar: cal))
                    .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
            }
        }
    }
}

private struct Sparkline: View {
    var points: [(Date, Double)]

    var body: some View {
        let values = points.map(\.1)
        let lo = (values.min() ?? 0) - 4, hi = (values.max() ?? 100) + 4
        let last = points.count - 1
        // Plotted by index so every month, the last one included, gets its letter.
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { i, point in
                LineMark(x: .value("Month", i), y: .value("Score", point.1))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Palette.ink.opacity(0.35))
                PointMark(x: .value("Month", i), y: .value("Score", point.1))
                    .symbolSize(i == last ? 40 : 14)
                    .foregroundStyle(i == last ? ScoreBand.color(for: Int(point.1.rounded())) : Palette.secondary.opacity(0.6))
            }
        }
        .chartXScale(domain: -0.5...(Double(last) + 0.5))
        .chartYScale(domain: lo...hi)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: Array(0...last)) { v in
                AxisValueLabel {
                    if let i = v.as(Int.self) {
                        Text(points[i].0.formatted(.dateTime.month(.narrow)))
                            .fontWeight(i == last ? .semibold : .regular)
                    }
                }
            }
        }
        .accessibilityLabel("Monthly average score")
    }
}

// MARK: Progress rows

private struct ProgressCard: View {
    var report: Insights.MonthReport
    var onOpen: (Insights.Metric) -> Void

    var body: some View {
        let cal = Calendar.current
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Progress").font(.system(size: 17, weight: .bold))
                    Spacer()
                    Text(report.hasComparison
                         ? "\(report.current.label(calendar: cal)) vs \(report.previous.label(calendar: cal))"
                         : report.current.label(calendar: cal))
                        .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                }
                .padding([.horizontal, .top], 18)
                .padding(.bottom, 6)
                ForEach(Array(report.metrics.enumerated()), id: \.element.metric) { i, p in
                    if i > 0 { Divider().overlay(Palette.stroke).padding(.leading, 66) }
                    Button { onOpen(p.metric) } label: { ProgressRow(progress: p) }
                        .buttonStyle(PressableStyle())
                }
                if !report.hasComparison, let starts = report.comparisonStarts {
                    Text("Comparison with last month starts \(starts.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                        .padding(.horizontal, 18)
                }
                Spacer().frame(height: 12)
            }
        }
    }
}

private struct ProgressRow: View {
    var progress: Insights.Progress

    var body: some View {
        let m = progress.metric
        HStack(spacing: 12) {
            Image(systemName: m.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(m.color)
                .frame(width: 36, height: 36)
                .background(Circle().fill(m.color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(m.title).font(.system(size: 16, weight: .semibold))
                Text(m.caption).font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 6)
            MiniBars(history: progress.history, color: m.color).frame(width: 46, height: 26)
            VStack(alignment: .trailing, spacing: 2) {
                Text(m.format(progress.current)).font(.system(size: 17, weight: .bold, design: .rounded))
                    .lineLimit(1)
                DeltaLabel(progress: progress)
            }
            .frame(minWidth: 64, alignment: .trailing)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Six tiny monthly bars, this month last and solid.
private struct MiniBars: View {
    var history: [Insights.MonthValue]
    var color: Color

    var body: some View {
        let top = history.compactMap(\.value).max() ?? 0
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(history.enumerated()), id: \.offset) { i, m in
                let fraction = top > 0 ? (m.value ?? 0) / top : 0
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(m.value == nil ? Palette.track : color.opacity(i == history.count - 1 ? 1 : 0.35))
                    .frame(height: m.value == nil ? 3 : max(3, 26 * fraction))
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

private struct QuietCard: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14)).foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22).fill(Palette.card))
    }
}

private struct EmptyInsightsCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(.white))
            Text("Your progress starts here").font(.system(size: 17, weight: .bold))
            Text("Log meals, sleep and workouts. Each day gets a coloured score in a calendar here, and you'll see whether this month beats the last.")
                .font(.system(size: 14)).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                legend(Palette.steps, "80+")
                legend(Palette.carbs, "60–79")
                legend(Palette.protein, "Under 60")
            }
            .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.card))
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.secondary)
        }
    }
}

// MARK: Metric detail

/// One metric: six months by month, then this month day by day.
private struct MetricDetailView: View {
    var metric: Insights.Metric
    @Environment(AppState.self) private var state

    var body: some View {
        let days = state.daySummaries()
        let report = Insights.monthReport(days, goals: state.insightGoals, today: .now)
        let progress = report.metrics.first { $0.metric == metric }
        let cal = Calendar.current
        let daily = days.filter { report.current.contains($0.date, calendar: cal) }.map { DayStat(date: $0.date, value: dailyValue($0)) }

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let progress {
                    MonthlyChartCard(progress: progress, goal: monthlyGoal,
                                     comparison: "\(report.current.label(calendar: cal)) vs \(report.previous.label(calendar: cal))")
                }
                ChartCard(title: "\(report.current.monthName(calendar: cal)) by day", symbol: dailySymbol, color: metric.color,
                          data: daily, goal: dailyGoal, format: dailyFormat, zeroCounts: metric == .move)
                Color.clear.frame(height: 90)
            }
            .padding(.horizontal, 20)
            .foregroundStyle(Palette.ink)
        }
        .background(Color.white)
        .navigationTitle(metric.title)
        .navigationBarTitleDisplayMode(.large)
    }

    private func dailyValue(_ d: DaySummary) -> Double {
        switch metric {
        case .score: Double(d.ratedScore ?? 0)
        case .sleep: d.sleepHours
        case .move: Double(d.workoutMinutes)
        case .steps: Double(d.steps)
        case .food: Double(d.calories)
        }
    }

    private var dailySymbol: String { metric == .food ? "fork.knife" : metric.symbol }

    private var dailyGoal: Double {
        let plan = state.plan
        switch metric {
        case .score: return 80
        case .sleep: return plan.sleepHours
        case .move: return Double(state.dailyWorkoutTarget)
        case .steps: return Double(plan.steps)
        case .food: return Double(plan.calories)
        }
    }

    private var monthlyGoal: Double? {
        let plan = state.plan
        switch metric {
        case .score: return 80
        case .sleep: return plan.sleepHours
        case .move: return Double(plan.weeklyActiveMinutes)
        case .steps: return Double(plan.steps)
        case .food: return nil
        }
    }

    private func dailyFormat(_ v: Double) -> String {
        switch metric {
        case .score: "\(Int(v.rounded()))"
        case .sleep: Coach.formatHours(v)
        case .move: "\(Int(v.rounded())) min"
        case .steps: Int(v.rounded()).formatted()
        case .food: "\(Int(v.rounded()).formatted()) kcal"
        }
    }
}

private struct MonthlyChartCard: View {
    var progress: Insights.Progress
    var goal: Double?
    var comparison: String

    var body: some View {
        let m = progress.metric
        let name = { (d: Date) in d.formatted(.dateTime.month(.abbreviated)) }
        let bars = progress.history.compactMap { h in h.value.map { (name(h.month), $0) } }
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Last 6 months", systemImage: m.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(m.color)
                    Spacer()
                    Text(m == .food ? "% of days on target" : m.caption)
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.format(progress.current)).font(.system(size: 28, weight: .bold, design: .rounded))
                    HStack(spacing: 6) {
                        DeltaLabel(progress: progress)
                        Text(progress.previous == nil ? comparison.components(separatedBy: " vs ").first ?? "" : comparison)
                            .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                    }
                }
                Chart {
                    ForEach(bars, id: \.0) { month, value in
                        BarMark(x: .value("Month", month), y: .value(m.title, m == .food ? value * 100 : value))
                            .foregroundStyle(month == bars.last?.0 ? m.color : m.color.opacity(0.35))
                            .cornerRadius(6)
                    }
                    if let goal {
                        RuleMark(y: .value("Goal", goal))
                            .foregroundStyle(Palette.secondary.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                // Every month keeps its slot, so a month without data shows as a gap.
                .chartXScale(domain: progress.history.map { name($0.month) })
                .chartYAxis {
                    AxisMarks(position: .trailing) { _ in
                        AxisGridLine().foregroundStyle(Palette.track)
                        AxisValueLabel()
                    }
                }
                .frame(height: 160)
            }
        }
    }
}

private struct ChartCard: View {
    var title: String
    var symbol: String
    var color: Color
    var data: [DayStat]
    var goal: Double
    var format: (Double) -> String
    /// Days at zero are real data (rest days), not missing data.
    var zeroCounts = false

    // Weekly ticks, skipping any too close to the trailing edge where the label would be truncated.
    private var weeklyTicks: [Date] {
        data.enumerated().filter { $0.offset % 7 == 0 && $0.offset <= data.count - 5 }.map(\.element.date)
    }

    var body: some View {
        let filled = data.filter { $0.value > 0 || zeroCounts }
        let avg = filled.isEmpty ? 0 : filled.map(\.value).reduce(0, +) / Double(filled.count)
        let hit = filled.filter { $0.value >= goal * 0.9 }.count

        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(title, systemImage: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(color)
                    Spacer()
                    Text("\(hit)/\(data.count) days on goal")
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(filled.isEmpty ? "No data yet" : format(avg))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("Daily average").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                Chart {
                    ForEach(data) { d in
                        BarMark(x: .value("Day", d.date, unit: .day), y: .value(title, d.value))
                            .foregroundStyle(d.value >= goal * 0.9 ? color : color.opacity(0.35))
                            .cornerRadius(2)
                    }
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(Palette.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .chartXAxis {
                    AxisMarks(values: weeklyTicks) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing) { _ in
                        AxisGridLine().foregroundStyle(Palette.track)
                        AxisValueLabel()
                    }
                }
                .frame(height: 150)
            }
        }
    }
}
