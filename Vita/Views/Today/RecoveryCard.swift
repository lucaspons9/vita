import SwiftUI

/// Last night's recovery on the Body page: the score, its parts with their weights, and what moved it.
struct RecoveryCard: View {
    var day: Date
    @Environment(AppState.self) private var state

    var body: some View {
        let recovery = state.recovery(on: day)
        DetailCard(title: "Last night recovery") {
            if let recovery, let score = recovery.score, let level = recovery.level {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(score)").font(.system(size: 44, weight: .bold)).monospacedDigit()
                    Text("/ 100").font(.system(size: 17)).foregroundStyle(Palette.secondary)
                    Spacer()
                    Text(level.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HomeHero.color(level))
                }
                if let factor = recovery.factor {
                    Text(factor).font(.system(size: 15, weight: .medium))
                }
                VStack(spacing: 14) {
                    ForEach(recovery.parts) { part in
                        row(part, reading: reading(part.kind, recovery))
                    }
                }
                .padding(.vertical, 4)
            } else {
                Text(recovery == nil ? "No night recorded." : "The score needs \(Recovery.nightsForScore) earlier nights and a heart reading.")
                    .font(.system(size: 15))
            }
            Text("Last 7 days")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.secondary)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            trend
        }
        .accessibilityIdentifier("body-recovery")
    }

    /// Each dot is that morning's score, the same number as above.
    private var trend: some View {
        let week = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: day) }
        let points = week.compactMap { date in
            state.recovery(on: date)?.score.map { DayStat(date: date, value: Double($0)) }
        }
        return WeekTrend(days: week, points: points)
    }

    private func reading(_ kind: Recovery.Part.Kind, _ recovery: Recovery) -> String {
        switch kind {
        case .hrv: recovery.hrv.value.map { "\(Int($0.rounded())) ms" } ?? ""
        case .restingHeart: recovery.resting.value.map { "\(Int($0.rounded())) bpm" } ?? ""
        case .sleep: "quality \(recovery.sleepQuality.total)"
        }
    }

    private func row(_ part: Recovery.Part, reading: String) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(part.kind.title).font(.system(size: 15, weight: .semibold))
                Text(reading).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                Spacer()
                Text("\(Int(part.score.rounded()))").font(.system(size: 15, weight: .bold)).monospacedDigit()
                Text("× \(Int((part.weight * 100).rounded()))%").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.stroke)
                    Capsule().fill(Palette.ink).frame(width: geo.size.width * part.score / 100)
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(part.kind.title) \(reading), scores \(Int(part.score.rounded())), counts \(Int((part.weight * 100).rounded())) percent")
    }
}
