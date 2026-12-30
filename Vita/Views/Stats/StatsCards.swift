import Charts
import SwiftUI

struct StatsTitle: View {
    var title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 18, weight: .bold))
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }
}

extension StatsArea {
    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .body: "heart.fill"
        case .sleep: "moon.fill"
        case .activity: "figure.walk"
        case .food: "fork.knife"
        }
    }

    var color: Color {
        switch self {
        case .body: Palette.protein
        case .sleep: Palette.sleep
        case .activity: Palette.steps
        case .food: Palette.food
        }
    }
}

/// A bar per day against the goal; the body is a line against your usual.
struct AreaChart: View {
    var series: AreaSeries
    var period: StatsPeriod
    var height: CGFloat = 96

    var body: some View {
        let unit: Calendar.Component = period == .quarter ? .weekOfYear : .day
        Chart {
            ForEach(series.bars) { bar in
                if series.area == .body {
                    LineMark(x: .value("Day", bar.date, unit: unit), y: .value("Value", bar.value))
                        .foregroundStyle(series.area.color)
                    PointMark(x: .value("Day", bar.date, unit: unit), y: .value("Value", bar.value))
                        .foregroundStyle(series.area.color)
                        .symbolSize(period == .week ? 40 : 14)
                } else {
                    BarMark(x: .value("Day", bar.date, unit: unit), y: .value("Value", bar.value), width: .ratio(0.65))
                        .foregroundStyle(series.area.color.opacity(series.goal <= 0 || series.met(bar.value) ? 1 : 0.35))
                        .cornerRadius(3)
                }
            }
            if series.goal > 0 {
                RuleMark(y: .value(series.area == .body ? "Usual" : "Goal", series.goal))
                    .foregroundStyle(Palette.secondary.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartXScale(domain: series.range)
        .chartYScale(domain: domain)
        .chartYAxis(.hidden)
        .chartXAxis {
            switch period {
            case .week:
                AxisMarks(values: .stride(by: .day)) {
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            case .month:
                AxisMarks(values: .stride(by: .day, count: 7)) {
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            case .quarter:
                AxisMarks(values: .stride(by: .month)) {
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
        }
        .environment(\.calendar, .vita)
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private var domain: ClosedRange<Double> {
        let values = series.bars.map(\.value) + (series.goal > 0 ? [series.goal] : [])
        let high = values.max() ?? 1
        // Heart rate from zero would look flat.
        guard series.area == .body else { return 0...max(high * 1.08, 1) }
        let low = values.min() ?? 0
        return (low - 4)...(high + 4)
    }
}

/// One area: what's happening in a sentence, then the period as a picture.
struct AreaCard: View {
    var series: AreaSeries
    var period: StatsPeriod
    var bandPaired: Bool

    var body: some View {
        let area = series.area
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: area.symbol).foregroundStyle(area.color)
                    Text(area.title).foregroundStyle(Palette.secondary)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Palette.secondary.opacity(0.6))
                }
                .font(.system(size: 13, weight: .semibold))

                VStack(alignment: .leading, spacing: 3) {
                    Text(area == .body && !bandPaired ? "Needs the band" : series.headline)
                        .font(.system(size: 17, weight: .bold))
                    if series.average != nil {
                        Text(series.detail(period))
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.secondary)
                    }
                }

                if !series.bars.isEmpty {
                    AreaChart(series: series, period: period)
                    if let line = series.goalLine {
                        Text(line).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.secondary)
                    } else if area == .body, series.goal > 0 {
                        Text("Dashed: your usual, \(series.format(series.goal))")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: Patterns

/// The clearest links found in your days, each with two bars.
struct PatternsCard: View {
    var patterns: [Insights.Pattern]
    var nights: Int

    var body: some View {
        Card(padding: 16) {
            if patterns.isEmpty {
                let left = Insights.patternNights - nights
                VStack(alignment: .leading, spacing: 4) {
                    Text(left > 0 ? "Still learning" : "Nothing clear yet").font(.system(size: 15, weight: .semibold))
                    Text(left > 0 ? "Needs about \(left) more \(left == 1 ? "night" : "nights") of sleep."
                         : "Your days don't show a clear link so far.")
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(patterns.prefix(3)) { finding($0) }
                }
            }
        }
    }

    private func finding(_ p: Insights.Pattern) -> some View {
        let names: (String, String) = switch p.cause {
        case .goodSleep: ("Good", "Short")
        case .workout: ("Workout", "None")
        case .walked: ("Reached", "Not")
        case .overCalories: ("Over", "Not")
        case .weekend: ("Weekend", "Weekday")
        }
        let format: (Double) -> String = switch p.effect {
        case .steps, .calories, .restingHeartRate: { Int($0.rounded()).formatted() }
        case .sleep: { Insights.formatHours($0) }
        }
        let color: Color = switch p.effect {
        case .steps: Palette.steps
        case .calories: Palette.food
        case .sleep: Palette.sleep
        case .restingHeartRate: Palette.protein
        }
        let most = max(p.with, p.without, 1)

        return VStack(alignment: .leading, spacing: 8) {
            Text(p.sentence).font(.system(size: 14.5, weight: .semibold))
            bar(names.0, format(p.with), p.with / most, color)
            bar(names.1, format(p.without), p.without / most, color.opacity(0.4))
        }
        .accessibilityElement(children: .combine)
    }

    private func bar(_ label: String, _ value: String, _ share: Double, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                .frame(width: 58, alignment: .leading)
            GeometryReader { geo in
                Capsule().fill(color).frame(width: max(geo.size.width * share, 6))
            }
            .frame(height: 7)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 52, alignment: .trailing)
        }
    }
}
