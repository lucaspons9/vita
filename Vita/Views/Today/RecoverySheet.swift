import SwiftUI

/// How the Recovery score is made: its parts, their weights and what moved it.
struct RecoverySheet: View {
    var day: Date
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let recovery = state.recovery(on: day)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Recovery").font(.system(size: 24, weight: .bold))
                    Spacer()
                    Button("Done") { dismiss() }.fontWeight(.semibold).frame(minHeight: 44)
                }
                if let recovery, let score = recovery.score, let level = recovery.level {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(score)").font(.system(size: 56, weight: .bold)).monospacedDigit()
                        Text("/ 100").font(.system(size: 17)).foregroundStyle(Palette.secondary)
                        Spacer()
                        Text(level.title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(HomeHero.color(level))
                    }
                    if let factor = recovery.factor {
                        Text(factor).font(.system(size: 16, weight: .medium))
                    }
                    VStack(spacing: 14) {
                        ForEach(recovery.parts) { part in
                            row(part, reading: reading(part.kind, recovery))
                        }
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Palette.homeCard))
                    if recovery.earlierNights < BandData.nightsForUsual {
                        note("Early estimate: \(recovery.earlierNights) of \(BandData.nightsForUsual) nights.")
                    }
                } else {
                    Text(recovery == nil ? "No night recorded." : "The score needs \(Recovery.nightsForScore) earlier nights and a heart reading.")
                        .font(.system(size: 16))
                }
                note("Low under 55 · Fair 55–64 · Good 65–79 · Great 80+")
                note("Heart signals score 70 at your usual. The weights and cut-offs are Vita's own, not validated. Not a medical measure.")
            }
            .padding(20)
        }
        .foregroundStyle(Palette.ink)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.homeBackground)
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

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondary)
    }
}
