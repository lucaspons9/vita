import Charts
import SwiftUI

/// The day's heart, the three signals against your usual, and their last seven days.
struct BodyDetailView: View {
    var day: Date = .now
    @Environment(AppState.self) private var state
    @State private var measure = Measure.resting
    @State private var showRecovery = false

    private enum Measure: String, CaseIterable, Identifiable {
        case resting = "Resting", hrv = "HRV", stress = "Stress"

        var id: String { rawValue }

        func value(_ night: NightSummary) -> Double? {
            switch self {
            case .resting: night.resting
            case .hrv: night.hrv
            case .stress: night.stress
            }
        }
    }

    var body: some View {
        DetailScreen(title: "Body", day: day) {
            if state.bandPaired {
                content
            } else {
                DetailCard {
                    Text("Connect your band to see heart rate, HRV and stress.")
                    NavigationLink("Connect your band") { BandDeviceView() }
                        .font(.system(size: 16, weight: .semibold))
                        .frame(minHeight: 44)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        let signals = BodySignals(state: state, day: day)
        DetailCard {
            Text(signals.verdict).font(.system(size: 22, weight: .bold))
            DayHeartChart(band: state.band, day: day, workouts: state.workouts(on: day), scrubs: true)
                .frame(height: 230)
            Text("The faint line is your usual day. Shaded: asleep.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
        }
        DetailCard {
            Button { showRecovery = true } label: {
                HStack {
                    Text("Recovery").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Text(state.recovery(on: day)?.score.map { "\($0) / 100" } ?? "–")
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.secondary)
                }
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Shows how it is worked out")
            .accessibilityIdentifier("body-recovery")
        }
        .sheet(isPresented: $showRecovery) { RecoverySheet(day: day) }
        DetailCard(title: "Against your usual") {
            BodyNumbers(signals: signals)
            ForEach(signals.all) { signal in
                if let usual = signal.usual {
                    HStack {
                        Text("Usual \(signal.name == "HRV" ? "HRV" : signal.name.lowercased())")
                        Spacer()
                        Text("\(Int(usual.lowerBound.rounded()))–\(Int(usual.upperBound.rounded())) \(signal.unit)").monospacedDigit()
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                }
            }
        }
        DetailCard(title: "Last 7 days") {
            Picker("Measure", selection: $measure) {
                ForEach(Measure.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            trend
        }
    }

    private var trend: some View {
        let week = NightSummary.week(band: state.band, to: day)
        let points = week.compactMap { night in measure.value(night).map { DayStat(date: night.day, value: $0) } }
        let low = points.map(\.value).min() ?? 0, high = points.map(\.value).max() ?? 1
        let pad = max((high - low) * 0.3, 2)
        let first = week.first?.day ?? day, last = week.last?.day ?? day
        return Chart(points) { point in
            LineMark(x: .value("Day", point.date), y: .value("Value", point.value))
                .foregroundStyle(Palette.ink)
            PointMark(x: .value("Day", point.date), y: .value("Value", point.value))
                .foregroundStyle(Palette.ink)
                .annotation(position: .top, spacing: 4) {
                    Text("\(Int(point.value.rounded()))").font(.system(size: 11)).foregroundStyle(Palette.secondary)
                }
        }
        .chartXScale(domain: first...last, range: .plotDimension(padding: 14))
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: week.map(\.day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), anchor: .top, collisionResolution: .disabled)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: 120)
    }
}
