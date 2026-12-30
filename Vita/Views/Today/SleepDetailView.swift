import Charts
import SwiftUI

/// The night in full, how its quality is computed, and the nights before it.
struct SleepDetailView: View {
    var day: Date = .now
    @Environment(AppState.self) private var state
    @State private var editing = false
    @State private var span = 7

    private struct Night: Identifiable {
        var day: Date
        var hours: Double?
        var quality: Int?
        var id: Date { day }
    }

    var body: some View {
        let night = state.bandPaired ? state.band.night(endingOn: day) : nil
        let edited = state.sleepLog(for: day) != nil
        let hours = edited || night == nil ? state.sleepHours(for: day) : night?.asleepHours ?? 0
        DetailScreen(title: "Sleep", day: day) {
            DetailCard {
                HStack(alignment: .firstTextBaseline) {
                    HomeValue(value: hours > 0 ? Coach.formatHours(hours) : "–", goal: "of \(Coach.formatHours(state.plan.sleepHours))")
                    Spacer()
                    Button("Edit") { editing = true }
                        .font(.system(size: 15, weight: .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Edit sleep")
                }
                if let night, !edited {
                    HStack {
                        time("Bed", night.start)
                        Spacer()
                        time("Up", night.end)
                    }
                    NightChart(night: night)
                } else if night != nil {
                    CardButton(text: "Back to the band's night", color: Palette.sleep) { state.clearSleepLog(for: day) }
                }
            }
            if let score = state.sleepScore(on: day) {
                quality(score)
            }
            history
        }
        .sheet(isPresented: $editing) { SleepCheckInSheet(day: day).sleepSheetStyle() }
    }

    private func time(_ name: String, _ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            Text(date, format: .dateTime.hour().minute()).font(.system(size: 20, weight: .bold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func quality(_ score: SleepScore) -> some View {
        DetailCard(title: "Quality \(score.total) / 100") {
            ForEach(score.parts) { part in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(part.kind.title).font(.system(size: 15, weight: .medium))
                        Spacer()
                        Text(measured(part)).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                        Text("\(Int(part.points.rounded()))/\(Int(part.kind.maxPoints))")
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.sleep.opacity(0.18))
                            Capsule().fill(Palette.sleep).frame(width: geo.size.width * part.points / part.kind.maxPoints)
                        }
                    }
                    .frame(height: 5)
                    Text(part.kind.target).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Vita's own weighting, not an industry standard.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
        }
    }

    private func measured(_ part: SleepScore.Part) -> String {
        switch part.kind {
        case .duration: Coach.formatHours(part.value)
        case .efficiency, .deep, .rem: "\(Int(part.value.rounded()))%"
        case .regularity: "\(Int(part.value.rounded())) min apart"
        }
    }

    // MARK: History

    /// The nights up to `day`, oldest first. Only nights measured or entered count.
    private func nightList(_ count: Int) -> [Night] {
        let cal = Calendar.current
        let end = cal.startOfDay(for: day)
        let hours = Dictionary(state.sleepHistory.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        return (0..<count).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: end) else { return nil }
            let known = state.sleepSource(for: date) == .assumed ? 0 : hours[date] ?? 0
            return Night(day: date, hours: known > 0 ? known : nil, quality: state.sleepScore(on: date)?.total)
        }
    }

    private var history: some View {
        let nights = nightList(span)
        let cal = Calendar.current
        let domain = (nights.first?.day ?? day)...(cal.date(byAdding: .day, value: 1, to: nights.last?.day ?? day) ?? day)
        return DetailCard(title: "Before") {
            Picker("Range", selection: $span) {
                Text("7 days").tag(7)
                Text("Month").tag(30)
            }
            .pickerStyle(.segmented)
            if nights.contains(where: { $0.quality != nil }) {
                Text("Quality").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                qualityChart(nights, domain)
                Text("Time asleep").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            hoursChart(nights, domain)
            if let line = consistency {
                Text(line).font(.system(size: 14, weight: .medium))
            }
        }
    }

    private func qualityChart(_ nights: [Night], _ domain: ClosedRange<Date>) -> some View {
        Chart {
            ForEach(nights) { night in
                if let quality = night.quality {
                    LineMark(x: .value("Day", night.day, unit: .day), y: .value("Quality", quality))
                        .foregroundStyle(Palette.sleep)
                    PointMark(x: .value("Day", night.day, unit: .day), y: .value("Quality", quality))
                        .symbolSize(span == 7 ? 50 : 18)
                        .foregroundStyle(Palette.sleep)
                        .annotation(position: .top, spacing: 3) {
                            if span == 7 {
                                Text("\(quality)").font(.system(size: 11, weight: .semibold))
                            }
                        }
                }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...120)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 80)
    }

    private func hoursChart(_ nights: [Night], _ domain: ClosedRange<Date>) -> some View {
        Chart {
            ForEach(nights) { night in
                if let hours = night.hours {
                    BarMark(x: .value("Day", night.day, unit: .day), y: .value("Hours", hours), width: .ratio(0.55))
                        .cornerRadius(3)
                        .foregroundStyle(Palette.sleep.opacity(0.45))
                        .annotation(position: .top, spacing: 2) {
                            if span == 7 {
                                Text(String(format: "%.1f", hours)).font(.system(size: 10)).foregroundStyle(Palette.secondary)
                            }
                        }
                }
            }
            RuleMark(y: .value("Goal", state.plan.sleepHours))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(Palette.secondary)
        }
        .chartXScale(domain: domain)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: span == 7 ? 1 : 7)) { _ in
                AxisValueLabel(format: span == 7 ? Date.FormatStyle.dateTime.weekday(.narrow) : Date.FormatStyle.dateTime.day(),
                               centered: span == 7)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: 130)
    }

    /// How far apart the last week's bedtimes were.
    private var consistency: String? {
        let cal = Calendar.current
        guard state.bandPaired, let after = cal.date(byAdding: .day, value: 1, to: day) else { return nil }
        // Minutes after noon, so bedtimes either side of midnight sit next to each other.
        let bedtimes = state.band.nightDays(before: after).suffix(7)
            .compactMap { state.band.night(endingOn: $0) }
            .map { ($0.start.minutesSinceMidnight + 12 * 60) % (24 * 60) }
        guard bedtimes.count >= 3, let early = bedtimes.min(), let late = bedtimes.max() else { return nil }
        let spread = late - early
        return spread <= 45 ? "Regular bedtime: within \(spread) min this week."
            : "Your bedtime moved by \(Insights.formatDuration(minutes: spread)) this week."
    }
}
