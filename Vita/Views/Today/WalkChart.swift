import Charts
import SwiftUI

struct WalkChart: View {
    var day: Date
    /// Meters walked in each hour, dated at its start.
    var hours: [DayStat]
    var workouts: [Workout]

    var body: some View {
        let top = max(hours.map(\.value).max() ?? 0, 200)
        let end = Calendar.current.startOfDay(for: day).addingTimeInterval(24 * 3600)
        Chart {
            RuleMark(y: .value("Nothing", 0))
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                .foregroundStyle(Palette.track)
            ForEach(hours.filter { $0.value > 0 }) { hour in
                BarMark(xStart: .value("From", hour.date.addingTimeInterval(4 * 60)),
                        xEnd: .value("To", hour.date.addingTimeInterval(56 * 60)),
                        yStart: .value("Nothing", 0), yEnd: .value("Walked", hour.value))
                    .cornerRadius(3)
                    .foregroundStyle(Palette.steps)
            }
            // Workouts sit in their own lane above the bars, as long as they lasted.
            ForEach(workouts) { workout in
                RectangleMark(xStart: .value("Start", workout.date),
                              xEnd: .value("End", min(workout.date.addingTimeInterval(Double(workout.minutes) * 60), end)),
                              yStart: .value("Lane", top * 1.16), yEnd: .value("Lane", top * 1.26))
                    .cornerRadius(2)
                    .foregroundStyle(Palette.ink)
                    .annotation(position: .top, spacing: 2) {
                        Text(workout.kind.title).font(.system(size: 13, weight: .semibold)).fixedSize()
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...(workouts.isEmpty ? top : top * 1.75))
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: [6, 12, 18].map { day.at(minutes: $0 * 60) }) { _ in
                AxisValueLabel(format: .dateTime.hour(), anchor: .topLeading, collisionResolution: .disabled)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: workouts.isEmpty ? 76 : 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// 6 AM, or earlier if you were already up and about.
    private var start: Date {
        let six = day.at(minutes: 6 * 60)
        let early = (hours.filter { $0.value >= 50 }.map(\.date) + workouts.map(\.date)).min() ?? six
        return min(six, early)
    }

    private var spoken: String {
        guard let busiest = hours.max(by: { $0.value < $1.value }), busiest.value > 0 else { return "No walking by the hour yet" }
        return "Walked most around \(busiest.date.formatted(date: .omitted, time: .shortened)), \(formatMeters(busiest.value))"
    }
}
