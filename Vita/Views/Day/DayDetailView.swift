import SwiftUI

/// Everything logged on one day, with a "+" that logs for that day.
struct DayDetailView: View {
    var day: Date
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var showSleep = false
    @State private var deletions = 0
    @State private var closing = false

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        let meals = state.meals(on: day)
        let workouts = state.workouts(on: day)
        let sleep = state.sleepHours(for: day)
        let walked = Int(state.walkHistory.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0)
        let score = state.score(for: day, progress: isToday ? state.dayProgress : 1)
        NavigationStack {
            List {
                Section {
                    header(score: score, calories: meals.reduce(0) { $0 + $1.calories })
                }

                Section("Sleep") {
                    Button { showSleep = true } label: {
                        row(symbol: "moon.fill", color: Palette.sleep,
                            title: sleep > 0 ? Coach.formatHours(sleep) : "Not logged",
                            detail: isToday ? "Last night" : "Night before",
                            trailing: sleep > 0 ? "Edit" : "Add")
                    }
                    .accessibilityHint("Log sleep for this night")
                }

                Section("Activity") {
                    row(symbol: "figure.walk", color: Palette.steps,
                        title: walked > 0 ? "\(formatMeters(walked)) walked" : "No walking recorded",
                        detail: "Goal \(formatMeters(state.plan.walkMeters))", trailing: "")
                    if workouts.isEmpty {
                        emptyRow("No workouts")
                    }
                    ForEach(workouts) { w in
                        row(symbol: w.kind.symbol, color: Palette.steps, title: w.kind.title,
                            detail: w.fromHealth ? "From Apple Health" : w.date.formatted(date: .omitted, time: .shortened),
                            trailing: "\(w.minutes) min")
                            .swipeActions {
                                if !w.fromHealth {
                                    Button("Delete", systemImage: "trash", role: .destructive) { delete { state.deleteWorkout(w) } }
                                }
                            }
                            .contextMenu {
                                if !w.fromHealth {
                                    Button("Delete", systemImage: "trash", role: .destructive) { delete { state.deleteWorkout(w) } }
                                }
                            }
                    }
                }

                if meals.isEmpty {
                    Section("Meals") { emptyRow("No meals") }
                }
                ForEach(MealType.allCases) { type in
                    let typed = meals.filter { $0.type == type }
                    if !typed.isEmpty {
                        Section {
                            ForEach(typed) { meal in
                                row(symbol: type.symbol, color: Palette.food, title: meal.title,
                                    detail: "P\(meal.protein) C\(meal.carbs) F\(meal.fat)",
                                    trailing: "\(meal.calories) kcal")
                                    .swipeActions {
                                        Button("Delete", systemImage: "trash", role: .destructive) { delete { state.deleteMeal(meal) } }
                                    }
                                    .contextMenu {
                                        Button("Delete", systemImage: "trash", role: .destructive) { delete { state.deleteMeal(meal) } }
                                    }
                            }
                        } header: {
                            HStack {
                                Text(type.title)
                                Spacer()
                                Text("\(typed.reduce(0) { $0 + $1.calories }) kcal")
                            }
                        }
                    }
                }

                Color.clear.frame(height: 70).listRowBackground(Color.clear)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .foregroundStyle(Palette.ink)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { closing = true; dismiss() }.fontWeight(.semibold)
                }
            }
            .overlay(alignment: .bottomTrailing) { AddMenuButton(day: day) }
            .sheet(isPresented: $showSleep) { SleepCheckInSheet(day: day).sleepSheetStyle() }
            .sensoryFeedback(.warning, trigger: deletions)
            .sensoryFeedback(.impact(weight: .light), trigger: closing) { _, new in new }
        }
        .presentationBackground(Palette.background)
    }

    private func delete(_ action: () -> Void) {
        action()
        deletions += 1
    }

    private var title: String {
        if isToday { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private func header(score: VitaScore, calories: Int) -> some View {
        HStack(spacing: 16) {
            ScoreDial(score: score.total, lineWidth: 7, fontSize: 20).frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text("Vita Score").font(.system(size: 15, weight: .semibold))
                Text(score.hint)
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(calories.formatted()).font(.system(size: 22, weight: .bold, design: .rounded))
                Text("of \(state.plan.calories.formatted()) kcal").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
        }
        .padding(.vertical, 6)
        .listRowBackground(Palette.card)
    }

    private func row(symbol: String, color: Color, title: String, detail: String, trailing: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(Circle().fill(color.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text(detail).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            Text(trailing).font(.system(size: 15, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(Palette.ink)
        .contentShape(Rectangle())
        .listRowBackground(Palette.card)
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text).font(.system(size: 15)).foregroundStyle(Palette.secondary).listRowBackground(Palette.card)
    }
}
