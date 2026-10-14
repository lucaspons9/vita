import SwiftUI

/// Read-only look at one day: score, sleep, workouts and meals.
struct DaySummarySheet: View {
    @Environment(AppState.self) private var state
    var day: Date

    var body: some View {
        let cal = Calendar.current
        let isToday = cal.isDateInToday(day)
        let score = state.score(for: day, progress: isToday ? state.dayProgress : 1)
        let meals = state.meals.filter { cal.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
        let workouts = state.workouts.filter { cal.isDate($0.date, inSameDayAs: day) }
        let sleep = state.sleepHistory.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        let steps = state.stepsHistory.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        let hasData = score.total > 0 || !meals.isEmpty || !workouts.isEmpty

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(isToday ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 24, weight: .bold))
                    .padding(.top, 24)

                if hasData {
                    Card {
                        HStack(spacing: 18) {
                            ScoreDial(score: score.total).frame(width: 76, height: 76)
                            VStack(alignment: .leading, spacing: 9) {
                                Text(score.hint).font(.system(size: 15, weight: .semibold))
                                ForEach(VitaScore.Part.allCases, id: \.self) { PartBar(part: $0, value: score.value($0)) }
                            }
                        }
                    }
                    HStack(spacing: 12) {
                        Fact(symbol: "moon.fill", color: Palette.sleep, title: "Sleep",
                             value: sleep > 0 ? Coach.formatHours(sleep) : "–")
                        Fact(symbol: "figure.walk", color: Palette.steps, title: "Steps",
                             value: steps > 0 ? Int(steps).formatted() : "–")
                        Fact(symbol: "flame.fill", color: Palette.food, title: "Calories",
                             value: meals.isEmpty ? "–" : meals.reduce(0) { $0 + $1.calories }.formatted())
                    }
                    if !workouts.isEmpty {
                        Section(title: "Workouts") {
                            ForEach(workouts) { w in
                                HStack(spacing: 12) {
                                    Image(systemName: w.kind.symbol).foregroundStyle(Palette.steps).frame(width: 24)
                                    Text(w.kind.title).font(.system(size: 16, weight: .medium))
                                    Spacer()
                                    Text("\(w.minutes) min").font(.system(size: 15, weight: .semibold, design: .rounded))
                                }
                                .padding(14)
                                .background(RoundedRectangle(cornerRadius: 18).fill(Palette.card))
                            }
                        }
                    }
                    Section(title: "Meals") {
                        if meals.isEmpty {
                            Text("No meals logged").font(.system(size: 15)).foregroundStyle(Palette.secondary)
                        } else {
                            ForEach(meals) { MealRow(meal: $0) }
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "calendar").font(.system(size: 28)).foregroundStyle(Palette.secondary)
                        Text("Nothing logged this day").font(.system(size: 16, weight: .semibold))
                        Text("Days with meals, sleep or workouts get a score.")
                            .font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .foregroundStyle(Palette.ink)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.white)
    }
}

private struct Fact: View {
    var symbol: String
    var color: Color
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(color)
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.card))
    }
}

private struct Section<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 18, weight: .bold))
            content
        }
    }
}
