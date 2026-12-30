import Charts
import SwiftUI

/// The day's meals and macros, the last week and what you eat most.
struct FoodDetailView: View {
    var day: Date = .now
    @Environment(AppState.self) private var state
    @State private var logging = false
    @State private var editing: Meal?

    var body: some View {
        let meals = state.meals(on: day)
        let plan = state.plan
        DetailScreen(title: "Food", day: day) {
            DetailCard {
                GoalBar(name: "Calories", value: meals.reduce(0) { $0 + $1.calories }, goal: plan.calories, unit: "kcal", color: Palette.food)
                GoalBar(name: "Protein", value: meals.reduce(0) { $0 + $1.protein }, goal: plan.protein, unit: "g", color: Palette.protein)
                GoalBar(name: "Carbs", value: meals.reduce(0) { $0 + $1.carbs }, goal: plan.carbs, unit: "g", color: Palette.carbs)
                GoalBar(name: "Fat", value: meals.reduce(0) { $0 + $1.fat }, goal: plan.fat, unit: "g", color: Palette.fat)
            }
            DetailCard(title: "Meals") {
                if meals.isEmpty {
                    Text("Nothing logged").font(.system(size: 15)).foregroundStyle(Palette.secondary)
                } else {
                    MealBar(meals: meals, goal: plan.calories)
                    ForEach(meals) { row($0) }
                }
                CardButton(text: "Add food", symbol: "plus", color: Palette.food) { logging = true }
            }
            DetailCard(title: "Last 7 days") { week(goal: plan.calories) }
            mostEaten
        }
        .sheet(isPresented: $logging) { VoiceLogSheet(day: day) }
        .sheet(item: $editing) { MealEditSheet(meal: $0) }
    }

    private func row(_ meal: Meal) -> some View {
        Button { editing = meal } label: {
            HStack(spacing: 12) {
                Image(systemName: meal.type.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.food)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Palette.food.opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text("\(meal.type.title) · \(meal.protein) g protein")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                }
                Spacer()
                Text("\(meal.calories) kcal").font(.system(size: 15, weight: .semibold)).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Edit or delete")
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) { state.deleteMeal(meal) }
        }
    }

    private func week(goal: Int) -> some View {
        let cal = Calendar.current
        let end = cal.startOfDay(for: day)
        let days: [DayStat] = (0..<7).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: end) else { return nil }
            return DayStat(date: date, value: Double(state.meals(on: date).reduce(0) { $0 + $1.calories }))
        }
        return Chart {
            ForEach(days) { stat in
                BarMark(x: .value("Day", stat.date, unit: .day), y: .value("Calories", stat.value), width: .ratio(0.55))
                    .cornerRadius(3)
                    .foregroundStyle(Palette.food)
            }
            RuleMark(y: .value("Goal", Double(goal)))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(Palette.secondary)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel().font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .frame(height: 140)
    }

    /// Over the last 30 days; the same food written differently counts once.
    @ViewBuilder private var mostEaten: some View {
        let since = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        let groups = Array(MealGroups.group(state.meals.filter { $0.date >= since }).filter { $0.meals.count > 1 }.prefix(4))
        if !groups.isEmpty {
            DetailCard(title: "What you eat most") {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    HStack {
                        Text(group.name).lineLimit(1)
                        Spacer()
                        Text("\(group.meals.count)×").foregroundStyle(Palette.secondary).monospacedDigit()
                    }
                    .font(.system(size: 15))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Fix a meal's name or numbers, or delete it.
private struct MealEditSheet: View {
    let meal: Meal
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var calories: Int
    @State private var protein: Int
    @State private var carbs: Int
    @State private var fat: Int

    init(meal: Meal) {
        self.meal = meal
        _title = State(initialValue: meal.title)
        _calories = State(initialValue: meal.calories)
        _protein = State(initialValue: meal.protein)
        _carbs = State(initialValue: meal.carbs)
        _fat = State(initialValue: meal.fat)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $title)
                number("Calories (kcal)", $calories)
                number("Protein (g)", $protein)
                number("Carbs (g)", $carbs)
                number("Fat (g)", $fat)
                Button("Delete meal", role: .destructive) {
                    state.deleteMeal(meal)
                    dismiss()
                }
            }
            .navigationTitle("Edit meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func number(_ name: String, _ value: Binding<Int>) -> some View {
        LabeledContent(name) {
            TextField(name, value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
        }
    }

    private func save() {
        if let i = state.loggedMeals.firstIndex(where: { $0.id == meal.id }) {
            var edited = state.loggedMeals[i]
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { edited.title = name }
            // New numbers replace the separate foods with one.
            if (calories, protein, carbs, fat) != (meal.calories, meal.protein, meal.carbs, meal.fat) {
                edited.items = [FoodItem(name: edited.title, calories: max(calories, 0), protein: max(protein, 0),
                                         carbs: max(carbs, 0), fat: max(fat, 0))]
            }
            state.loggedMeals[i] = edited
            state.refreshNudges()
        }
        dismiss()
    }
}
