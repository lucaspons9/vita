import Charts
import SwiftUI

/// Home's top card: your heart over the last 24 hours, with the night and any workout marked on the line.
struct HeartCard: View {
    var heart: HeartDay
    var workouts: [Workout]
    var lastSync: Date?
    var isSyncing = false

    private let faint = Color.white.opacity(0.66)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 14)).foregroundStyle(faint)
                    Text(value)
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
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            chart
            if isSyncing || lastSync != nil {
                BandStatus(lastSync: lastSync, isSyncing: isSyncing).foregroundStyle(faint)
            }
        }
        .padding(18)
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 24).fill(Palette.hero))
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

    private struct Tick {
        var date: Date
        var text: String
        var anchor: UnitPoint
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

    /// Both ends, bedtime and wake-up; an end gives way when it would touch one of the others.
    private var ticks: [Tick] {
        let room: TimeInterval = 4 * 3600
        let night = heart.night.map { (start: max($0.start, heart.start), end: $0.end) }
        var out: [Tick] = []
        if night.map({ $0.start.timeIntervalSince(heart.start) >= room }) ?? true {
            out.append(Tick(date: heart.start, text: clock(heart.start), anchor: .topLeading))
        }
        if let night {
            out.append(Tick(date: night.start, text: clock(night.start), anchor: .top))
            out.append(Tick(date: night.end, text: clock(night.end), anchor: .top))
        }
        if night.map({ heart.end.timeIntervalSince($0.end) >= room }) ?? true {
            out.append(Tick(date: heart.end, text: heart.isToday ? "Now" : clock(heart.end), anchor: .topTrailing))
        }
        return out
    }

    private func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
    }

    private var chart: some View {
        let range = range, ticks = ticks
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
            ForEach(Array(heart.runs.enumerated()), id: \.offset) { index, run in
                ForEach(run, id: \.date) { sample in
                    LineMark(x: .value("Time", sample.date), y: .value("Heart rate", sample.bpm), series: .value("Stretch", index))
                }
            }
            .interpolationMethod(.monotone)
            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .foregroundStyle(Palette.heart)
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
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: ticks.map(\.date)) { mark in
                if ticks.indices.contains(mark.index) {
                    AxisValueLabel(anchor: ticks[mark.index].anchor, collisionResolution: .disabled) {
                        Text(ticks[mark.index].text).font(.system(size: 13)).foregroundStyle(faint)
                    }
                }
            }
        }
        .frame(height: 134)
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
