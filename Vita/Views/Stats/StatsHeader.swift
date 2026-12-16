import SwiftUI

/// Top of Stats: the title, which period is shown, and the Weeks / Months switch.
struct StatsHeader: View {
    @Binding var unit: Insights.PeriodUnit
    var interval: DateInterval?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Stats").font(.system(size: 28, weight: .bold))
                if let interval {
                    Text(rangeLabel(interval))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
            SegmentedToggle(options: [(Insights.PeriodUnit.week, "Weeks"), (.month, "Months")], selection: $unit)
                .frame(width: 176)
        }
        .padding(.top, 12)
    }

    private func rangeLabel(_ interval: DateInterval) -> String {
        switch unit {
        case .week:
            let last = interval.end.addingTimeInterval(-1)
            return "\(interval.start.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day()))"
        case .month:
            return interval.start.formatted(.dateTime.month(.wide).year())
        }
    }
}
