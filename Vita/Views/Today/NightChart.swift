import SwiftUI

/// One row per sleep stage, with its total at the end; the row names double as the legend.
struct NightChart: View {
    var night: BandNight

    private let rowHeight: CGFloat = 30
    private let barHeight: CGFloat = 20

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            column(alignment: .leading) { stage in
                Text(stage.title).foregroundStyle(Palette.secondary)
            }
            VStack(spacing: 6) {
                stretches
                HStack {
                    Text(night.start, format: .dateTime.hour().minute())
                    Spacer()
                    Text(night.end, format: .dateTime.hour().minute())
                }
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
            }
            column(alignment: .trailing) { stage in
                Text(total(stage)).fontWeight(.medium).monospacedDigit()
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func column(alignment: HorizontalAlignment, @ViewBuilder text: @escaping (SleepStage) -> some View) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            ForEach(SleepStage.allCases) { text($0).frame(height: rowHeight) }
        }
        .font(.system(size: 13))
        .fixedSize(horizontal: true, vertical: false)
    }

    private var stretches: some View {
        Canvas { context, size in
            let length = night.end.timeIntervalSince(night.start)
            func x(_ date: Date) -> CGFloat { size.width * date.timeIntervalSince(night.start) / length }
            func middle(_ stage: SleepStage) -> CGFloat { (CGFloat(stage.rawValue) + 0.5) * rowHeight }

            // Thin steps join one stretch to the next, under the bars.
            for (a, b) in zip(night.stretches, night.stretches.dropFirst()) where a.stage != b.stage {
                var step = Path()
                step.move(to: CGPoint(x: x(b.start), y: middle(a.stage)))
                step.addLine(to: CGPoint(x: x(b.start), y: middle(b.stage)))
                context.stroke(step, with: .color(Palette.track), lineWidth: 1)
            }
            for stretch in night.stretches {
                let bar = CGRect(x: x(stretch.start), y: middle(stretch.stage) - barHeight / 2,
                                 width: max(x(stretch.end) - x(stretch.start), 2), height: barHeight)
                context.fill(Path(roundedRect: bar, cornerRadius: min(4, bar.width / 2)), with: .color(color(stretch.stage)))
            }
        }
        .frame(height: rowHeight * CGFloat(SleepStage.allCases.count))
    }

    private func color(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake: Palette.sleepAwake
        case .rem: Palette.sleepREM
        case .light: Palette.sleepLight
        case .deep: Palette.sleepDeep
        }
    }

    private func total(_ stage: SleepStage) -> String {
        Insights.formatDuration(minutes: Int((night.seconds(in: stage) / 60).rounded()))
    }

    private var spoken: String {
        let times = "Asleep between \(night.start.formatted(date: .omitted, time: .shortened)) and \(night.end.formatted(date: .omitted, time: .shortened))"
        return ([times] + SleepStage.allCases.map { "\($0.title) \(total($0))" }).joined(separator: ", ")
    }
}
