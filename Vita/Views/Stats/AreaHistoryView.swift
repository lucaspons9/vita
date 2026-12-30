import SwiftUI

/// One area over the period picked on Stats: the chart, the extra figures and every day.
struct AreaHistoryView: View {
    var area: StatsArea
    var period: StatsPeriod
    @Environment(AppState.self) private var state

    var body: some View {
        let days = StatsData.days(state)
        let series = StatsData.series(days, area: area, period: period, goals: state.insightGoals)

        DetailScreen(title: area.title, day: .now) {
            Text(period == .week ? "Last 7 days" : period == .month ? "Last 30 days" : "Last 3 months")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.secondary)

            if area == .body, !state.bandPaired {
                DetailCard {
                    Text("Connect your band to see heart rate, HRV and stress.")
                    NavigationLink("Connect your band") { BandDeviceView() }
                        .font(.system(size: 16, weight: .semibold))
                        .frame(minHeight: 44)
                }
            }

            DetailCard {
                Text(series.headline).font(.system(size: 17, weight: .bold))
                if series.average != nil {
                    Text(series.detail(period)).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    AreaChart(series: series, period: period, height: 170)
                    if let line = series.goalLine {
                        Text(line).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                    }
                }
                if area != .body {
                    NavigationLink("Change goal") { GoalsView() }
                        .font(.system(size: 14, weight: .semibold))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("area-goal")
                }
            }

            let extra = figures(days, series: series)
            if !extra.isEmpty {
                DetailCard(title: "Averages") {
                    ForEach(extra, id: \.0) { name, value in
                        HStack {
                            Text(name)
                            Spacer()
                            Text(value).fontWeight(.semibold)
                        }
                        .font(.system(size: 14.5))
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            if !series.daily.isEmpty {
                DetailCard(title: "Day by day") {
                    LazyVStack(spacing: 0) {
                        ForEach(series.daily.reversed()) { stat in
                            NavigationLink {
                                dayPage(stat.date)
                            } label: {
                                row(stat, series: series)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dayPage(_ day: Date) -> some View {
        switch area {
        case .sleep: SleepDetailView(day: day)
        case .activity: ActivityDetailView(day: day)
        case .food: FoodDetailView(day: day)
        case .body: BodyDetailView(day: day)
        }
    }

    private func row(_ stat: DayStat, series: AreaSeries) -> some View {
        HStack {
            Text(stat.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            Spacer()
            Text(series.format(stat.value)).foregroundStyle(Palette.secondary)
            if area != .body, series.goal > 0 {
                Image(systemName: series.met(stat.value) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(series.met(stat.value) ? area.color : Palette.secondary.opacity(0.4))
                    .accessibilityLabel(series.met(stat.value) ? "On goal" : "Off goal")
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.secondary.opacity(0.6))
        }
        .font(.system(size: 14.5))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// What the chart doesn't show, averaged over the period.
    private func figures(_ days: [DaySummary], series: AreaSeries) -> [(String, String)] {
        let cal = Calendar.current
        let inPeriod = Insights.window(days, 0, period.days - 1, today: .now, calendar: cal)
        func mean(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        func whole(_ value: Double) -> String { Int(value.rounded()).formatted() }
        var out: [(String, String)] = []
        func add(_ name: String, _ values: [Double], _ format: (Double) -> String) {
            if let v = mean(values) { out.append((name, format(v))) }
        }
        let since = cal.date(byAdding: .day, value: -(period.days - 1), to: cal.startOfDay(for: .now)) ?? .now

        switch area {
        case .sleep:
            add("Sleep score", inPeriod.compactMap { $0.sleepScore.map(Double.init) }, whole)
        case .activity:
            add("Distance a day", inPeriod.filter { $0.walkMeters > 0 }.map { Double($0.walkMeters) }) { formatMeters($0) }
            add("Burned a day", inPeriod.compactMap { $0.activeCalories.map(Double.init) }) { "\(whole($0)) kcal" }
            let minutes = inPeriod.reduce(0) { $0 + $1.workoutMinutes }
            if minutes > 0 {
                out.append(("Workouts a week", Insights.formatDuration(minutes: Int((Double(minutes) / Double(period.days) * 7).rounded()))))
            }
        case .food:
            add("Protein a day", inPeriod.filter { $0.mealCount >= 2 }.map { Double($0.protein) }) { "\(whole($0)) g" }
        case .body:
            add("HRV", state.band.hrv.filter { $0.date >= since }.map(\.value)) { "\(whole($0)) ms" }
            add("Stress", state.band.stress.filter { $0.date >= since }.map(\.value), whole)
            add("Recovery", inPeriod.compactMap { $0.recovery.map(Double.init) }, whole)
        }
        return out
    }
}
