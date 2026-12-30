import SwiftUI

/// Resting heart rate, HRV and stress of one day against your usual.
struct BodySignals {
    struct Signal: Identifiable {
        var name: String
        var unit: String
        var value: Double?
        var usual: ClosedRange<Double>?
        var worseAbove: Bool

        var id: String { name }

        var isOff: Bool {
            guard let value, let usual else { return false }
            return worseAbove ? value > usual.upperBound : value < usual.lowerBound
        }

        var text: String { value.map { "\(Int($0.rounded()))" } ?? "–" }

        var status: String {
            guard let value else { return "No reading" }
            guard let usual else { return "Learning" }
            if value > usual.upperBound { return "Above usual" }
            return value < usual.lowerBound ? "Below usual" : "Normal"
        }
    }

    var resting: Signal
    var hrv: Signal
    var stress: Signal

    var all: [Signal] { [resting, hrv, stress] }

    @MainActor
    init(state: AppState, day: Date) {
        let recovery = state.recovery(on: day)
        // Resting comes from last night. HRV and stress average the whole day, from midnight.
        let band = state.band
        resting = Signal(name: "Night low", unit: "bpm", value: recovery?.resting.value, usual: recovery?.resting.usual, worseAbove: true)
        hrv = Signal(name: "HRV", unit: "ms", value: Self.hrv(band, on: day),
                     usual: Self.usual(before: day) { Self.hrv(band, on: $0).map { log($0) } }(0.1).map { exp($0.lowerBound)...exp($0.upperBound) },
                     worseAbove: false)
        stress = Signal(name: "Stress", unit: "", value: Self.stress(band, on: day),
                        usual: Self.usual(before: day) { Self.stress(band, on: $0) }(5), worseAbove: true)
    }

    /// The day's HRV: the mean of ln(HRV), like the night value.
    static func hrv(_ band: BandData, on day: Date) -> Double? {
        mean(band.hrv.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.map { log($0.value) }).map { exp($0) }
    }

    static func stress(_ band: BandData, on day: Date) -> Double? {
        mean(band.stress.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.map(\.value))
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// Mean ± 1 sd of the daily values over the four weeks before `day`; nil with too few days.
    private static func usual(before day: Date, _ value: (Date) -> Double?) -> (Double) -> ClosedRange<Double>? {
        let cal = Calendar.current
        let values = (1...28).compactMap { cal.date(byAdding: .day, value: -$0, to: day).flatMap(value) }
        return { minimumSD in
            guard values.count >= Recovery.nightsForScore, let mean = mean(values) else { return nil }
            let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
            let sd = max(variance.squareRoot(), minimumSD)
            return (mean - sd)...(mean + sd)
        }
    }
}

/// The three numbers side by side, each with a dot showing where it sits against your usual range.
struct BodyNumbers: View {
    var signals: BodySignals

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(signals.all) { signal in
                VStack(alignment: .leading, spacing: 1) {
                    Text(signal.name).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(signal.text)
                            .font(.system(size: 22, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(signal.unit).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    }
                    UsualGauge(signal: signal)
                        .padding(.top, 5)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(signal.name) \(signal.text) \(signal.unit), \(signal.status)")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A short track with your usual range in its middle third and a dot for the value; orange when it's on the worse side.
private struct UsualGauge: View {
    var signal: BodySignals.Signal

    var body: some View {
        if let value = signal.value, let usual = signal.usual {
            let span = max(usual.upperBound - usual.lowerBound, 0.1)
            let place = min(max((value - (usual.lowerBound - span)) / (3 * span), 0), 1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.stroke).frame(height: 4)
                    Capsule().fill(Palette.secondary.opacity(0.6))
                        .frame(width: geo.size.width / 3, height: 4)
                        .offset(x: geo.size.width / 3)
                    Circle().fill(signal.isOff ? Palette.protein : Palette.ink)
                        .frame(width: 9, height: 9)
                        .offset(x: place * (geo.size.width - 9))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(width: 72, height: 10)
        } else {
            Text(signal.status)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.secondary)
        }
    }
}
