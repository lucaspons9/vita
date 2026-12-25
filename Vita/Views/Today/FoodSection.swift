import SwiftUI

/// The day's calories as one bar, a block per meal; the empty part is what's left.
struct FoodSection: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onVoice: () -> Void

    var body: some View {
        let meals = state.meals(on: day)
        let plan = state.plan
        let kcal = meals.reduce(0) { $0 + $1.calories }
        HomeSection(title: "Food", note: meals.isEmpty ? "Nothing logged" : "\(meals.count) meal\(meals.count == 1 ? "" : "s")") {
            HomeValue(value: kcal.formatted(), goal: "of \(plan.calories.formatted()) kcal")
            MealBar(meals: meals, goal: plan.calories)
            HStack {
                macro("Protein", meals.reduce(0) { $0 + $1.protein }, plan.protein)
                Spacer(minLength: 6)
                macro("Carbs", meals.reduce(0) { $0 + $1.carbs }, plan.carbs)
                Spacer(minLength: 6)
                macro("Fat", meals.reduce(0) { $0 + $1.fat }, plan.fat)
            }
            // Logs to the day shown. Without AI features the sheet offers them and lets you type instead.
            CardButton(text: "Dictate what you ate", symbol: "mic.fill", color: Palette.food, action: onVoice)
                .accessibilityIdentifier("log-food")
        }
    }

    private func macro(_ name: String, _ value: Int, _ goal: Int) -> some View {
        let amount = Text("\(value)").fontWeight(.semibold).foregroundStyle(Palette.ink)
        return Text("\(name) \(amount)/\(goal) g")
            .font(.system(size: 14))
            .monospacedDigit()
            .foregroundStyle(Palette.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityLabel("\(name) \(value) of \(goal) grams")
    }
}
