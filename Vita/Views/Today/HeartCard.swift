import Charts
import SwiftUI

/// Home's top card: your heart over the last 24 hours, with the night and any workout marked on the line.
struct HeartCard: View {
    var heart: HeartDay
    var workouts: [Workout]
    var lastSync: Date?
    /// The point under the finger.
    @State private var picked: HeartSample?

    private let faint = Color.white.opacity(0.66)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
            HStack {
                Text(picked.map { "Heart rate at \(clock($0.date))" } ?? title).font(.system(size: 14)).foregroundStyle(faint)
                Spacer()
                if let lastSync { BandStatus(lastSync: lastSync).foregroundStyle(faint) }
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(picked.map { "\(Int($0.bpm.rounded()))" } ?? value)
                        .font(.system(size: 60, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    if heart.isToday, let resting = heart.resting {
                        Text("Resting \(resting)").contentTransition(.numericText())
                    }
                    if heart.resting != nil { Text(usual).contentTransition(.numericText()) }
                }
                .font(.system(size: 14))
                .foregroundStyle(faint)
                .padding(.bottom, 11)
            }
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            chart
        }
        .padding(18)
        .foregroundStyle(.white)
        .sensoryFeedback(.selection, trigger: picked?.date)
        .animation(.smooth(duration: 0.8), value: heart.latest)
    }

    private var title: String {
        guard heart.isToday else { return "Resting heart rate" }
        // The band syncs now and then, so an older reading says when it's from.
        return heart.end.timeIntervalSince(heart.latest.date) < 15 * 60
            ? "Heart rate now" : "Heart rate at \(heart.latest.date.formatted(date: .omitted, time: .shortened))"
    }

    private var value: String {
        if heart.isToday { return "\(Int(heart.latest.bpm.rounded()))" }
        return heart.resting.map { "\($0)" } ?? "–"
    }

    private var usual: String {
        if let range = heart.usualResting { return "Usually \(range.lowerBound) to \(range.upperBound)" }
        let n = heart.nightsUntilUsual
        return "Your usual in \(n) night\(n == 1 ? "" : "s")"
    }

    // MARK: Chart

    private struct Peak: Identifiable {
        var id: UUID
        var title: String
        var sample: HeartSample
    }

    private var peaks: [Peak] {
        workouts.compactMap { workout in
            let end = workout.date.addingTimeInterval(Double(workout.minutes) * 60)
            return heart.peak(from: workout.date, to: end).map { Peak(id: workout.id, title: workout.kind.title, sample: $0) }
        }
    }

    /// Room for a workout even on a quiet day, so small wobbles don't look dramatic.
    private var range: ClosedRange<Double> {
        let values = heart.runs.joined().map(\.bpm)
        return ((values.min() ?? 50) - 6)...max((values.max() ?? 100) + 8, 115)
    }

    /// Every four hours from midnight, inside the window.
    private var hours: [Date] {
        let midnight = Calendar.current.startOfDay(for: heart.start)
        return stride(from: 0, through: 48, by: 4)
            .map { midnight.addingTimeInterval(Double($0) * 3600) }
            // Room for the label at the right edge.
            .filter { $0 >= heart.start && $0 <= heart.end.addingTimeInterval(-3600) }
    }

    private func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
    }

    private var chart: some View {
        let range = range
        return Chart {
            if let night = heart.night {
                RectangleMark(xStart: .value("Bedtime", max(night.start, heart.start)), xEnd: .value("Wake-up", night.end),
                              yStart: .value("Lowest", range.lowerBound), yEnd: .value("Highest", range.upperBound))
                    .foregroundStyle(Palette.night)
                    .cornerRadius(8)
                    .annotation(position: .overlay, alignment: .top) {
                        Text("Asleep").font(.system(size: 13)).foregroundStyle(faint).padding(.top, 5)
                    }
            }
            ForEach(Array(zip(heart.runs, heart.runs.dropFirst()).enumerated()), id: \.offset) { index, pair in
                if let a = pair.0.last, let b = pair.1.first {
                    ForEach([a, b], id: \.date) { sample in
                        LineMark(x: .value("Time", sample.date), y: .value("Heart rate", sample.bpm), series: .value("Stretch", "gap\(index)"))
                    }
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [2, 5]))
                    .foregroundStyle(Palette.heart.opacity(0.55))
                }
            }
            ForEach(Array(heart.runs.enumerated()), id: \.offset) { index, run in
                ForEach(run, id: \.date) { sample in
                    LineMark(x: .value("Time", sample.date), y: .value("Heart rate", sample.bpm), series: .value("Stretch", "run\(index)"))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Palette.heart)
                }
            }
            if let picked {
                RuleMark(x: .value("Time", picked.date))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(.white.opacity(0.6))
                PointMark(x: .value("Time", picked.date), y: .value("Heart rate", picked.bpm))
                    .symbolSize(90)
                    .foregroundStyle(.white)
            }
            ForEach(peaks) { peak in
                PointMark(x: .value("Time", peak.sample.date), y: .value("Heart rate", peak.sample.bpm))
                    .symbolSize(0)
                    // Close to the right edge the name goes before the peak.
                    .annotation(position: heart.end.timeIntervalSince(peak.sample.date) < 4 * 3600 ? .leading : .trailing, spacing: 8) {
                        Text(peak.title).font(.system(size: 13)).foregroundStyle(.white)
                    }
            }
            if let last = heart.runs.last?.last {
                PointMark(x: .value("Time", last.date), y: .value("Heart rate", last.bpm))
                    .symbolSize(60)
                    .foregroundStyle(Palette.heart)
            }
        }
        .chartXScale(domain: heart.start...heart.end, range: .plotDimension(endPadding: 5))
        .chartYScale(domain: range)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .stride(by: 20)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.white.opacity(0.18))
                AxisValueLabel().font(.system(size: 12)).foregroundStyle(faint)
            }
        }
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: hours) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.white.opacity(0.18))
                AxisValueLabel(format: .dateTime.hour(), anchor: .top, collisionResolution: .disabled)
                    .font(.system(size: 12))
                    .foregroundStyle(faint)
            }
        }
        .chartOverlay { chart in
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .scrub { x in
                        guard let x, let frame = chart.plotFrame,
                              let date: Date = chart.value(atX: x - geo[frame].minX) else { picked = nil; return }
                        picked = heart.runs.joined().min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
                    }
            }
        }
        .frame(minHeight: 140, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        var parts = ["Heart rate over 24 hours"]
        if let night = heart.night {
            parts.append("asleep from \(night.start.formatted(date: .omitted, time: .shortened)) to \(night.end.formatted(date: .omitted, time: .shortened))")
        }
        parts += peaks.map { "\($0.title) peaking at \(Int($0.sample.bpm.rounded()))" }
        return parts.joined(separator: ", ")
    }
}
