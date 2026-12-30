import Charts
import SwiftUI

/// One day's heart rate (or heart rate variability), midnight to midnight, filling in as the day goes. A gray band shows your usual
/// range and the night is shaded and named.
struct DayHeartChart: View {
    var band: BandData
    var day: Date
    var workouts: [Workout]
    /// Hold and slide to read a point.
    var scrubs = false
    /// The reading rides on the marker instead of a line above the chart (Home).
    var floatingReadout = false
    /// Draws the band's HRV readings in place of heart rate. `HeartSample.bpm` then holds milliseconds.
    var variability = false
    private var unit: String { variability ? "ms" : "bpm" }
    private var color: Color { variability ? Palette.ink : Palette.heart }
    /// HRV comes about once an hour, so one missed reading shouldn't break the line.
    private var maxGap: TimeInterval { variability ? 2 * 3600 : 3600 }
    @State private var picked: HeartSample?

    /// Your usual range around one half hour.
    private struct Usual {
        var date: Date
        var low: Double
        var high: Double
    }

    private struct Series {
        var start: Date
        var end: Date
        var runs: [[HeartSample]]
        var usual: [[Usual]]
        var nights: [DateInterval]
        var range: ClosedRange<Double>
    }

    var body: some View {
        let data = data
        VStack(alignment: .leading, spacing: 6) {
            if scrubs, !floatingReadout {
                Text(picked.map { "\(Int($0.bpm.rounded())) \(unit) at \($0.date.formatted(date: .omitted, time: .shortened))" }
                     ?? "Hold to read a moment")
                    .font(.system(size: 13, weight: picked == nil ? .regular : .semibold))
                    .foregroundStyle(picked == nil ? Palette.secondary : Palette.ink)
            }
            chart(data)
                .overlay {
                    if data.runs.isEmpty {
                        Text(variability ? "No HRV data yet" : "No heart data yet").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                }
        }
        .sensoryFeedback(.selection, trigger: picked?.date)
    }

    private var data: Series {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let samples = readings(from: start, to: min(end, .now)).filter { $0.date < end }
        var runs = HeartDay.runs(HeartDay.averaged(samples, from: start, every: 30 * 60), maxGap: maxGap)
        // The line ends on the latest reading itself, not on its half hour's average.
        if let latest = samples.last, let end = runs.last?.last, latest.date > end.date {
            runs[runs.count - 1].append(latest)
        }

        let usual = usualRange(from: start)

        // This morning's night from the left edge, and tonight's if it began before midnight.
        var nights: [DateInterval] = []
        if let night = band.night(endingOn: start), night.end > start, night.end <= end {
            nights.append(DateInterval(start: max(night.start, start), end: night.end))
        }
        if let night = band.night(endingOn: end), night.start >= start, night.start < end {
            nights.append(DateInterval(start: night.start, end: end))
        }

        let values = runs.joined().map(\.bpm) + usual.joined().flatMap { [$0.low, $0.high] }
        let range = variability
            ? max((values.min() ?? 20) - 8, 0)...((values.max() ?? 80) + 12)
            : ((values.min() ?? 50) - 6)...max((values.max() ?? 100) + 8, 115)
        return Series(start: start, end: end, runs: runs, usual: usual, nights: nights, range: range)
    }

    private func readings(from start: Date, to end: Date) -> [HeartSample] {
        guard variability else { return band.heart(from: start, to: end) }
        return band.hrv.filter { $0.date >= start && $0.date <= end }
            .map { HeartSample(date: $0.date, bpm: $0.value) }
            .sorted { $0.date < $1.date }
    }

    /// Where you usually are around each half hour, from the two weeks before `start` (three days at least). It
    /// pools the hour and a half either side, spans the middle 60% of days and is never narrower than
    /// `narrowest`, then is evened out so it reads as a calm band rather than a second heart line.
    private func usualRange(from start: Date) -> [[Usual]] {
        let cal = Calendar.current
        let before = cal.date(byAdding: .day, value: -14, to: start) ?? start
        let earlier = readings(from: before, to: start).filter { $0.date < start }
        var buckets: [Int: [Date: [Double]]] = [:]
        for sample in earlier {
            let day = cal.startOfDay(for: sample.date)
            buckets[Int(sample.date.timeIntervalSince(day) / 1800), default: [:]][day, default: []].append(sample.bpm)
        }
        let points: [Usual] = (0..<48).compactMap { bucket in
            guard buckets[bucket] != nil else { return nil }
            var days: [Date: [Double]] = [:]
            for near in (bucket - 3)...(bucket + 3) {
                days.merge(buckets[near] ?? [:], uniquingKeysWith: +)
            }
            guard days.count >= 3 else { return nil }
            let sorted = days.values.map { $0.reduce(0, +) / Double($0.count) }.sorted()
            func quantile(_ q: Double) -> Double {
                let position = q * Double(sorted.count - 1)
                let below = Int(position), above = min(below + 1, sorted.count - 1)
                return sorted[below] + (sorted[above] - sorted[below]) * (position - Double(below))
            }
            let narrowest = variability ? 10.0 : 14.0
            let low = quantile(0.2), high = quantile(0.8)
            let widen = max(narrowest - (high - low), 0) / 2
            return Usual(date: start.addingTimeInterval((Double(bucket) + 0.5) * 1800),
                         low: low - widen, high: high + widen)
        }
        let runs: [[Usual]] = points.reduce(into: []) { runs, point in
            if let last = runs.last?.last, point.date.timeIntervalSince(last.date) <= maxGap {
                runs[runs.count - 1].append(point)
            } else {
                runs.append([point])
            }
        }
        return runs.map { run in
            run.indices.map { i in
                let near = run[max(i - 2, 0)...min(i + 2, run.count - 1)]
                return Usual(date: run[i].date, low: near.reduce(0) { $0 + $1.low } / Double(near.count),
                             high: near.reduce(0) { $0 + $1.high } / Double(near.count))
            }
        }
    }

    private func chart(_ data: Series) -> some View {
        let marks = [0, 6, 12, 18, 24].map { data.start.addingTimeInterval(Double($0) * 3600) }
        return Chart {
            ForEach(data.nights, id: \.start) { night in
                RectangleMark(xStart: .value("Bedtime", night.start), xEnd: .value("Wake-up", night.end),
                              yStart: .value("Lowest", data.range.lowerBound), yEnd: .value("Highest", data.range.upperBound))
                    .foregroundStyle(Palette.night)
                    .cornerRadius(6)
                    .annotation(position: .overlay, alignment: .top) {
                        // Too narrow for the word when tonight has only just begun.
                        if night.duration >= 2 * 3600 {
                            Text("Sleep")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.secondary)
                                .padding(.top, 4)
                        }
                    }
            }
            ForEach(Array(data.usual.enumerated()), id: \.offset) { index, run in
                ForEach(run, id: \.date) { point in
                    AreaMark(x: .value("Time", point.date), yStart: .value("Usual low", point.low),
                             yEnd: .value("Usual high", point.high), series: .value("Stretch", "usual\(index)"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Palette.secondary.opacity(0.28))
                }
            }
            lines(data.runs, name: "today", color: color, width: 2.2)
            ForEach(workouts) { workout in
                peak(workout, data)
            }
            if let last = data.runs.last?.last {
                PointMark(x: .value("Time", last.date), y: .value("Heart rate", last.bpm))
                    .symbolSize(50)
                    .foregroundStyle(color)
                    // Today only, and out of the way while you read another moment.
                    .annotation(position: data.end.timeIntervalSince(last.date) < 3 * 3600 ? .leading : .trailing, spacing: 4) {
                        if picked == nil, Calendar.current.isDateInToday(day) {
                            Text(variability ? "\(Int(last.bpm.rounded())) ms" : "\(Int(last.bpm.rounded()))")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(color)
                        }
                    }
            }
            if let picked {
                RuleMark(x: .value("Time", picked.date))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Palette.secondary)
                    .annotation(position: .top, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        if floatingReadout {
                            Text("\(Int(picked.bpm.rounded())) \(unit) · \(picked.date.formatted(date: .omitted, time: .shortened))")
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
        guard let low = values.min(), let high = values.max() else {
            return variability ? "No HRV data yet" : "No heart data yet"
        }
        if variability {
            return "Heart rate variability over the day, between \(Int(low.rounded())) and \(Int(high.rounded())) milliseconds"
        }
        return "Heart rate over the day, between \(Int(low.rounded())) and \(Int(high.rounded())) beats a minute"
    }
}
