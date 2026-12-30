import Charts
import SwiftUI

/// One day's heart rate, midnight to midnight, filling in as the day goes. A faint line shows your usual day and
/// the night is shaded.
struct DayHeartChart: View {
    var band: BandData
    var day: Date
    var workouts: [Workout]
    /// Hold and slide to read a point.
    var scrubs = false
    /// The reading rides on the marker instead of a line above the chart (Home).
    var floatingReadout = false
    @State private var picked: HeartSample?

    private struct Series {
        var start: Date
        var end: Date
        var runs: [[HeartSample]]
        var usual: [[HeartSample]]
        var nights: [DateInterval]
        var range: ClosedRange<Double>
    }

    var body: some View {
        let data = data
        VStack(alignment: .leading, spacing: 6) {
            if scrubs, !floatingReadout {
                Text(picked.map { "\(Int($0.bpm.rounded())) bpm at \($0.date.formatted(date: .omitted, time: .shortened))" }
                     ?? "Hold to read a moment")
                    .font(.system(size: 13, weight: picked == nil ? .regular : .semibold))
                    .foregroundStyle(picked == nil ? Palette.secondary : Palette.ink)
            }
            chart(data)
                .overlay {
                    if data.runs.isEmpty {
                        Text("No heart data yet").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                }
        }
        .sensoryFeedback(.selection, trigger: picked?.date)
    }

    private var data: Series {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let samples = band.heart(from: start, to: min(end, .now)).filter { $0.date < end }
        let runs = HeartDay.runs(HeartDay.averaged(samples, from: start, every: 30 * 60), maxGap: 60 * 60)

        // Your usual day: each half hour averaged over the two weeks before, once there are a few days.
        let before = cal.date(byAdding: .day, value: -14, to: start) ?? start
        let earlier = band.heart(from: before, to: start).filter { $0.date < start }
        var usual: [[HeartSample]] = []
        if Set(earlier.map { cal.startOfDay(for: $0.date) }).count >= 3 {
            let buckets = Dictionary(grouping: earlier) { Int($0.date.timeIntervalSince(cal.startOfDay(for: $0.date)) / 1800) }
            let line = buckets.filter { $0.key < 48 }.map { bucket, group in
                HeartSample(date: start.addingTimeInterval((Double(bucket) + 0.5) * 1800),
                            bpm: group.reduce(0) { $0 + $1.bpm } / Double(group.count))
            }
            .sorted { $0.date < $1.date }
            usual = HeartDay.runs(line, maxGap: 60 * 60)
        }

        // This morning's night from the left edge, and tonight's if it began before midnight.
        var nights: [DateInterval] = []
        if let night = band.night(endingOn: start), night.end > start, night.end <= end {
            nights.append(DateInterval(start: max(night.start, start), end: night.end))
        }
        if let night = band.night(endingOn: end), night.start >= start, night.start < end {
            nights.append(DateInterval(start: night.start, end: end))
        }

        let values = (runs + usual).joined().map(\.bpm)
        let range = ((values.min() ?? 50) - 6)...max((values.max() ?? 100) + 8, 115)
        return Series(start: start, end: end, runs: runs, usual: usual, nights: nights, range: range)
    }

    private func chart(_ data: Series) -> some View {
        let marks = [0, 6, 12, 18, 24].map { data.start.addingTimeInterval(Double($0) * 3600) }
        return Chart {
            ForEach(data.nights, id: \.start) { night in
                RectangleMark(xStart: .value("Bedtime", night.start), xEnd: .value("Wake-up", night.end),
                              yStart: .value("Lowest", data.range.lowerBound), yEnd: .value("Highest", data.range.upperBound))
                    .foregroundStyle(Palette.night)
                    .cornerRadius(6)
            }
            lines(data.usual, name: "usual", color: Palette.secondary.opacity(0.35), width: 1.5)
            lines(data.runs, name: "today", color: Palette.heart, width: 2.2)
            ForEach(workouts) { workout in
                peak(workout, data)
            }
            if let last = data.runs.last?.last {
                PointMark(x: .value("Time", last.date), y: .value("Heart rate", last.bpm))
                    .symbolSize(50)
                    .foregroundStyle(Palette.heart)
            }
            if let picked {
                RuleMark(x: .value("Time", picked.date))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Palette.secondary)
                    .annotation(position: .top, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        if floatingReadout {
                            Text("\(Int(picked.bpm.rounded())) bpm · \(picked.date.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.onInk)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Capsule().fill(Palette.ink))
                        }
                    }
                PointMark(x: .value("Time", picked.date), y: .value("Heart rate", picked.bpm))
                    .symbolSize(80)
                    .foregroundStyle(Palette.ink)
            }
        }
        .chartXScale(domain: data.start...data.end)
        .chartYScale(domain: data.range)
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: 20)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Palette.stroke)
                AxisValueLabel().font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }
        }
        .chartXAxis {
            AxisMarks(values: marks) { mark in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Palette.stroke)
                AxisValueLabel(anchor: mark.index == 0 ? .topLeading : mark.index == 4 ? .topTrailing : .top,
                               collisionResolution: .disabled) {
                    Text(String(format: "%02d", mark.index * 6))
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondary)
                }
            }
        }
        .chartOverlay { chart in
            if scrubs {
                GeometryReader { geo in
                    Color.clear
                        .contentShape(Rectangle())
                        .scrub { x in
                            guard let x, let frame = chart.plotFrame,
                                  let date: Date = chart.value(atX: x - geo[frame].minX) else { picked = nil; return }
                            picked = data.runs.joined().min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
                        }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(data))
    }

    @ChartContentBuilder
    private func lines(_ runs: [[HeartSample]], name: String, color: Color, width: CGFloat) -> some ChartContent {
        ForEach(Array(runs.enumerated()), id: \.offset) { index, run in
            ForEach(run, id: \.date) { sample in
                LineMark(x: .value("Time", sample.date), y: .value("Heart rate", sample.bpm),
                         series: .value("Stretch", "\(name)\(index)"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(color)
            }
        }
    }

    @ChartContentBuilder
    private func peak(_ workout: Workout, _ data: Series) -> some ChartContent {
        let finish = workout.date.addingTimeInterval(Double(workout.minutes) * 60)
        if let top = data.runs.joined().filter({ $0.date >= workout.date && $0.date <= finish }).max(by: { $0.bpm < $1.bpm }) {
            PointMark(x: .value("Time", top.date), y: .value("Heart rate", top.bpm))
                .symbolSize(0)
                // Close to the right edge the name goes before the peak.
                .annotation(position: data.end.timeIntervalSince(top.date) < 6 * 3600 ? .leading : .trailing, spacing: 6) {
                    Text(workout.kind.title).font(.system(size: 12, weight: .semibold))
                }
        }
    }

    private func spoken(_ data: Series) -> String {
        let values = data.runs.joined().map(\.bpm)
        guard let low = values.min(), let high = values.max() else { return "No heart data yet" }
        return "Heart rate over the day, between \(Int(low.rounded())) and \(Int(high.rounded())) beats a minute"
    }
}
