import Charts
import SwiftUI

/// Steps hour by hour, with the day's workouts over them.
struct StepsChart: View {
    var day: Date
    /// Steps in each hour, dated at its start.
    var hours: [DayStat]
    var workouts: [Workout]
    /// Draws another measure by the hour, such as calories, in place of steps.
    var color = Palette.steps
    var unit = "steps"
    /// The least the tallest bar stands for, so a quiet day doesn't look busy.
    var floor = 300.0
    /// Sets where the day starts, so a second chart lines up with the steps above it.
    var stepHours: [DayStat]?

    var body: some View {
        let top = max(hours.map(\.value).max() ?? 0, floor)
        let end = Calendar.current.startOfDay(for: day).addingTimeInterval(24 * 3600)
        // Bars and lanes are separate functions: in one builder the compiler gives up type-checking.
        Chart {
            RuleMark(y: .value("Nothing", 0))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                .foregroundStyle(Palette.stroke)
            ForEach(hours.filter { $0.value > 0 }) { bar($0) }
            // Workouts sit in their own lane above the bars, as long as they lasted.
            ForEach(workouts) { lane($0, height: top, until: end) }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...(workouts.isEmpty ? top : top * 1.75))
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: [6, 12, 18].map { day.at(minutes: $0 * 60) }) { _ in
                AxisValueLabel(format: .dateTime.hour(), anchor: .topLeading, collisionResolution: .disabled)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: workouts.isEmpty ? 72 : 100)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func bar(_ hour: DayStat) -> some ChartContent {
        let from: Date = hour.date.addingTimeInterval(4 * 60)
        let to: Date = hour.date.addingTimeInterval(56 * 60)
        return RectangleMark(xStart: .value("From", from), xEnd: .value("To", to),
                       yStart: .value("Nothing", 0.0), yEnd: .value("Steps", hour.value))
            .cornerRadius(3)
            .foregroundStyle(color)
    }

    private func lane(_ workout: Workout, height: Double, until end: Date) -> some ChartContent {
        let finish: Date = min(workout.date.addingTimeInterval(Double(workout.minutes) * 60), end)
        let low: Double = height * 1.16
        let high: Double = height * 1.26
        return RectangleMark(xStart: .value("Start", workout.date), xEnd: .value("End", finish),
                             yStart: .value("Lane", low), yEnd: .value("Lane", high))
            .cornerRadius(2)
            .foregroundStyle(Palette.ink)
            .annotation(position: .top, spacing: 2) {
                Text(workout.kind.title).font(.system(size: 12, weight: .semibold)).fixedSize()
            }
    }

    /// 6 AM, or earlier if you were already up and about.
    private var start: Date {
        let six = day.at(minutes: 6 * 60)
        let early = ((stepHours ?? hours).filter { $0.value >= 70 }.map(\.date) + workouts.map(\.date)).min() ?? six
        return min(six, early)
    }

    private var spoken: String {
        guard let busiest = hours.max(by: { $0.value < $1.value }), busiest.value > 0 else { return "No \(unit) by the hour yet" }
        return "Most \(unit) around \(busiest.date.formatted(date: .omitted, time: .shortened)), \(Int(busiest.value.rounded()))"
    }
}
