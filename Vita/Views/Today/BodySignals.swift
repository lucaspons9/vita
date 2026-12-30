import SwiftUI

/// Resting heart rate, HRV and stress of one day against your usual, and a verdict on them.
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
        // Without a night there is still stress: today's latest, or the day's average.
        let ofDay = state.band.stress.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
        let fallback: Double? = Calendar.current.isDateInToday(day)
            ? ofDay.last?.value
            : (ofDay.isEmpty ? nil : ofDay.reduce(0) { $0 + $1.value } / Double(ofDay.count))
        resting = Signal(name: "Resting", unit: "bpm", value: recovery?.resting.value, usual: recovery?.resting.usual, worseAbove: true)
        hrv = Signal(name: "HRV", unit: "ms", value: recovery?.hrv.value, usual: recovery?.hrv.usual, worseAbove: false)
        stress = Signal(name: "Stress", unit: "", value: recovery?.stress.value ?? fallback, usual: recovery?.stress.usual, worseAbove: true)
    }

    var verdict: String {
        if all.allSatisfy({ $0.value == nil }) { return "No readings yet" }
        if all.allSatisfy({ $0.value == nil || $0.usual == nil }) { return "Learning your usual" }
        let off = all.filter(\.isOff)
        if off.count > 1 { return "\(off.count) signals off your usual" }
        switch off.first?.name {
        case "Resting": return "Resting heart rate is high"
        case "HRV": return "HRV below your usual"
        case "Stress": return "More stress than usual"
        default: return "All normal"
        }
    }
}

/// The three numbers side by side.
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
                    Text(signal.status)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(signal.isOff ? Palette.protein : Palette.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
