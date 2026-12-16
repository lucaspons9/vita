import SwiftUI

/// "At a glance": the four areas side by side for the current period. Tapping one jumps to its section.
struct StatsOverviewCard: View {
    var periods: [Insights.Period]
    var unit: Insights.PeriodUnit
    var goals: InsightGoals
    var onSelect: (StatsSection) -> Void

    var body: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("At a glance").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text("vs your usual").font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                }
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow { tile(.sleep); tile(.walking) }
                    GridRow { tile(.workouts); tile(.food) }
                }
            }
        }
    }

    private func tile(_ area: TrendArea) -> some View {
        let current = periods.last.flatMap(area.value)
        let delta = current.flatMap { area.delta(current: $0, usual: Insights.usual(periods, area.value), goal: area.goal(goals)) }
        return Button { onSelect(area.section) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Label(area.metricTitle, systemImage: area.symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(area.color)
                    .lineLimit(1)
                Text(current.map(area.format) ?? "—")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Group {
                    if let delta {
                        Text(delta.short).foregroundStyle(delta.tone)
                    } else {
                        Text(current == nil ? "Nothing yet" : "No usual yet").foregroundStyle(Palette.secondary)
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("glance-\(area.rawValue)")
    }
}
