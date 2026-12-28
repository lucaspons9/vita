import Charts
import SwiftUI

/// Home's second top card: your numbers against your normal. The pale band is your usual range; red is outside it
/// on the worse side.
struct RecoveryCard: View {
    var recovery: Recovery?
    var isToday: Bool
    /// The last seven nights, oldest first.
    var week: [NightSummary]
    var lastSync: Date?
    /// The row whose week is charted.
    @State private var shown = Measure.resting

    private enum Measure {
        case resting, hrv, sleep, stress

        var title: String {
            switch self {
            case .resting: "Resting heart, last 7 nights"
            case .hrv: "HRV in ms, last 7 nights"
            case .sleep: "Hours asleep, last 7 nights"
            case .stress: "Average stress, last 7 days"
            }
        }

        func value(_ night: NightSummary) -> Double? {
            switch self {
            case .resting: night.resting
            case .hrv: night.hrv
            case .sleep: night.sleep
            case .stress: night.stress
            }
        }
    }

    private let faint = Color.white.opacity(0.66)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
            HStack {
                Text("Recovery").font(.system(size: 14)).foregroundStyle(faint)
                Spacer()
                if let lastSync { BandStatus(lastSync: lastSync).foregroundStyle(faint) }
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(recovery?.score.map { "\($0)" } ?? "–")
                        .font(.system(size: 60, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                Spacer()
                Text(note).font(.system(size: 14)).foregroundStyle(faint).padding(.bottom, 11)
            }
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            if let recovery {
                row(.resting, "Resting heart", recovery.resting, scale: 40...90, worseAbove: true) { "\(Int($0.rounded()))" }
                row(.hrv, "HRV", recovery.hrv, scale: 10...100, worseAbove: false) { "\(Int($0.rounded())) ms" }
                row(.sleep, "Sleep", recovery.sleep, scale: 3...10, worseAbove: false) {
                    Insights.formatDuration(minutes: Int(($0 * 60).rounded()))
                }
                row(.stress, isToday ? "Stress now" : "Stress", recovery.stress, scale: 0...100, worseAbove: true, text: stressWord)
            }
            trend(usual: usual(of: shown))
        }
        .padding(18)
        .foregroundStyle(.white)
        .sensoryFeedback(.selection, trigger: shown)
    }

    private func usual(of measure: Measure) -> ClosedRange<Double>? {
        switch measure {
        case .resting: recovery?.resting.usual
        case .hrv: recovery?.hrv.usual
        case .sleep: recovery?.sleep.usual
        case .stress: recovery?.stress.usual
        }
    }

    private var note: String {
        guard let recovery else { return "No night recorded" }
        let nights = recovery.earlierNights
        if nights < Recovery.nightsForScore {
            let n = Recovery.nightsForScore - nights
            return "Score in \(n) night\(n == 1 ? "" : "s")"
        }
        return nights < BandData.nightsForUsual ? "Early: \(nights) of \(BandData.nightsForUsual) nights" : "Out of 100"
    }

    /// The chosen measure over the week, with your usual range behind it.
    private func trend(usual: ClosedRange<Double>?) -> some View {
        let points = week.compactMap { night in shown.value(night).map { (day: night.day, value: $0) } }
        let all = points.map(\.value) + (usual.map { [$0.lowerBound, $0.upperBound] } ?? [])
        let low = all.min() ?? 0, high = all.max() ?? 1
        let pad = max((high - low) * 0.2, 0.5)
        let first = week.first?.day ?? .now, last = week.last?.day ?? .now
        return VStack(alignment: .leading, spacing: 8) {
            Text(shown.title).font(.system(size: 13)).foregroundStyle(faint)
            Chart {
                if let usual {
                    RectangleMark(xStart: .value("From", first), xEnd: .value("To", last),
                                  yStart: .value("Usual from", usual.lowerBound), yEnd: .value("Usual to", usual.upperBound))
                        .foregroundStyle(.white.opacity(0.14))
                }
                ForEach(points, id: \.day) { point in
                    LineMark(x: .value("Day", point.day), y: .value("Value", point.value))
                        .foregroundStyle(.white.opacity(0.7))
                    PointMark(x: .value("Day", point.day), y: .value("Value", point.value))
                        .symbolSize(point.day == last ? 70 : 28)
                        .foregroundStyle(.white)
                }
            }
            .chartXScale(domain: first...last, range: .plotDimension(padding: 14))
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.white.opacity(0.18))
                    AxisValueLabel().font(.system(size: 12)).foregroundStyle(faint)
                }
            }
            .chartXAxis {
                AxisMarks(values: week.map(\.day)) { mark in
                    if week.indices.contains(mark.index) {
                        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
                            Text(week[mark.index].day.formatted(.dateTime.weekday(.narrow)))
                                .font(.system(size: 11))
                                .foregroundStyle(faint)
                        }
                    }
                }
            }
            .frame(minHeight: 96, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown.title + ": " + points.map { String(format: "%.0f", $0.value) }.joined(separator: ", "))
    }

    private func stressWord(_ value: Double) -> String {
        switch value {
        case ..<30: "Calm"
        case ..<60: "Balanced"
        case ..<80: "High"
        default: "Very high"
        }
    }

    private func row(_ measure: Measure, _ name: String, _ reading: Recovery.Reading, scale: ClosedRange<Double>,
                     worseAbove: Bool, text: (Double) -> String) -> some View {
        // Once there's a usual range, the bar is centred on it.
        let domain = reading.usual.map { usual in
            let half = max((usual.upperBound - usual.lowerBound) * 2, 1)
            let middle = (usual.lowerBound + usual.upperBound) / 2
            return (middle - half)...(middle + half)
        } ?? scale
        func position(_ x: Double) -> CGFloat {
            CGFloat(min(max((x - domain.lowerBound) / (domain.upperBound - domain.lowerBound), 0), 1))
        }
        let outside = reading.value.map { v in
            reading.usual.map { worseAbove ? v > $0.upperBound : v < $0.lowerBound } ?? false
        } ?? false
        let line = HStack(spacing: 12) {
            Text(name).frame(width: 104, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    if let usual = reading.usual {
                        Capsule().fill(.white.opacity(0.28))
                            .frame(width: (position(usual.upperBound) - position(usual.lowerBound)) * geo.size.width)
                            .offset(x: position(usual.lowerBound) * geo.size.width)
                    }
                    if let value = reading.value {
                        Capsule().fill(outside ? Palette.heart : .white)
                            .frame(width: 6, height: 18)
                            .offset(x: position(value) * (geo.size.width - 6))
                    }
                }
                .frame(height: geo.size.height)
            }
            .frame(height: 12)
            Text(reading.value.map(text) ?? "–")
                .fontWeight(.semibold)
                .monospacedDigit()
                .frame(width: 72, alignment: .trailing)
                .contentTransition(.numericText())
        }
        .font(.system(size: 15))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .ignore)
        return Button { shown = measure } label: {
            line
                .frame(height: 30)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(shown == measure ? 0.1 : 0)))
                .contentShape(Rectangle())
                .padding(.horizontal, -8)
                .padding(.vertical, -4)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(name) \(reading.value.map(text) ?? "not recorded")\(outside ? ", worse than your usual" : "")")
        .accessibilityHint("Charts the last seven days")
        .accessibilityAddTraits(shown == measure ? .isSelected : [])
    }
}
