import Charts
import SwiftUI

/// The night in full, how its quality is computed, and the nights before it.
struct SleepDetailView: View {
    var day: Date = .now
    @Environment(AppState.self) private var state
    @State private var editing = false
    @State private var span = 7
    @State private var showsQualityDetails = false
    @State private var editingWeights = false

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
                HStack(spacing: 2) {
                    HomeValue(value: hours > 0 ? Coach.formatHours(hours) : "–", goal: "")
                    Button { editing = true } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit sleep")
                    Spacer(minLength: 4)
                    Text("Goal \(Coach.formatHours(state.plan.sleepHours))")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.secondary)
                }
                if night != nil {
                    Divider()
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
        .sheet(isPresented: $editing) { SleepCheckInSheet(day: day) }
        .sheet(isPresented: $editingWeights) { SleepWeightsSheet(weights: state.sleepWeights) }
    }

    private func time(_ name: String, _ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            Text(date, format: .dateTime.hour().minute()).font(.system(size: 20, weight: .bold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// A row per part with what was measured and earned; the targets wait behind "Details".
    private func quality(_ score: SleepScore) -> some View {
        DetailCard {
            HStack {
                Text("Quality: \(score.total)/100")
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { editingWeights = true } label: {
                    Label("Weights", systemImage: "pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.sleep)
                .accessibilityLabel("Edit weights")
            }
            ForEach(score.parts) { part in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(part.kind.title).font(.system(size: 15, weight: .medium))
                        Spacer()
                        Text(measured(part)).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                        Text("\(Int(part.points.rounded()))/\(Int(part.maxPoints))")
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.sleep.opacity(0.18))
                            Capsule().fill(Palette.sleep)
                                .frame(width: geo.size.width * part.points / max(part.maxPoints, 1))
                        }
                    }
                    .frame(height: 5)
                    if showsQualityDetails {
                        Text(part.kind.target).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if showsQualityDetails {
                Text("The starting weights are Vita's own, not an industry standard.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
            }
            Button {
                withAnimation { showsQualityDetails.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text(showsQualityDetails ? "Hide details" : "Details")
                    Image(systemName: showsQualityDetails ? "chevron.up" : "chevron.down")
                }
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.sleep)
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
                HStack(spacing: 14) {
                    legend("Time asleep") { RoundedRectangle(cornerRadius: 2).fill(Palette.sleep.opacity(0.35)) }
                    legend("Quality") { Circle().fill(Palette.sleep) }
                }
            }
            nightsChart(nights, domain)
            if let line = consistency {
                Text(line).font(.system(size: 14, weight: .medium))
            }
        }
    }

    private func legend(_ name: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: 5) {
            mark().frame(width: 8, height: 8).accessibilityHidden(true)
            Text(name).font(.system(size: 13)).foregroundStyle(Palette.secondary)
        }
    }

    /// Hours as bars with the quality line over them. The sleep goal and a quality of 100 are the same height,
    /// so hours read on the left axis and quality on the right.
    private func nightsChart(_ nights: [Night], _ domain: ClosedRange<Date>) -> some View {
        let goal = state.plan.sleepHours
        let top = max((nights.compactMap(\.hours).max() ?? 0) * 1.1, goal * 1.18)
        return Chart {
            ForEach(nights) { night in
                if let hours = night.hours {
                    BarMark(x: .value("Day", night.day, unit: .day), y: .value("Hours", hours), width: .ratio(0.55))
                        .cornerRadius(3)
                        .foregroundStyle(Palette.sleep.opacity(0.35))
                        // Inside the foot of the bar, clear of the quality line.
                        .annotation(position: .overlay, alignment: .bottom) {
                            if span == 7 {
                                Text(String(format: "%.1f", hours)).font(.system(size: 10)).fixedSize().padding(.bottom, 4)
                            }
                        }
                }
            }
            ForEach(nights) { night in
                if let quality = night.quality {
                    let height = Double(quality) / 100 * goal
                    LineMark(x: .value("Day", night.day, unit: .day), y: .value("Quality", height))
                        .foregroundStyle(Palette.sleep)
                    PointMark(x: .value("Day", night.day, unit: .day), y: .value("Quality", height))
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
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, goal / 2, goal]) { value in
                // The goal's gridline is dashed.
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: value.index == 2 ? [3, 3] : []))
                    .foregroundStyle(Palette.secondary.opacity(value.index == 2 ? 1 : 0.25))
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text("\(hours.formatted(.number.precision(.fractionLength(0...1))))h")
                            .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    }
                }
            }
            AxisMarks(position: .trailing, values: [0, goal / 2, goal]) { value in
                AxisValueLabel {
                    Text(["0", "50", "100"][value.index])
                        .font(.system(size: 11)).foregroundStyle(Palette.sleep)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: span == 7 ? 1 : 7)) { _ in
                AxisValueLabel(format: span == 7 ? Date.FormatStyle.dateTime.weekday(.narrow) : Date.FormatStyle.dateTime.day(),
                               centered: span == 7)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: 220)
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

/// How many of the 100 points each part of the sleep score is worth.
private struct SleepWeightsSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var points: [SleepScore.Part.Kind: Int]

    init(weights: [String: Int]) {
        _points = State(initialValue: Dictionary(uniqueKeysWithValues: SleepScore.Part.Kind.allCases.map {
            ($0, weights[$0.rawValue] ?? Int($0.maxPoints))
        }))
    }

    private var total: Int { points.values.reduce(0, +) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(SleepScore.Part.Kind.allCases, id: \.self) { kind in
                        Stepper(value: Binding(get: { points[kind] ?? 0 }, set: { points[kind] = $0 }), in: 0...100, step: 5) {
                            HStack {
                                Text(kind.title)
                                Spacer()
                                Text("\(points[kind] ?? 0)").monospacedDigit().foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                } footer: {
                    Text(total == 100 ? "Total 100" : "Total \(total). It has to add up to 100.")
                }
                Button("Reset to Vita's weights") {
                    for kind in SleepScore.Part.Kind.allCases { points[kind] = Int(kind.maxPoints) }
                }
            }
            .navigationTitle("Weights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        state.sleepWeights = Dictionary(uniqueKeysWithValues: points.map { ($0.key.rawValue, $0.value) })
                        dismiss()
                    }
                    .disabled(total != 100)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
