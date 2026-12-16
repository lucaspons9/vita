import Foundation

/// A dish you eat often ("Ham and cheese sandwich"), estimated once and logged in one tap.
struct Dish: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    /// Optional short name for the widget buttons, e.g. "Sandwich".
    var shortName: String? = nil
    /// The meal it usually is; it can still be shown under (and logged as) any meal.
    var meal: MealType
    /// A second meal it's also for, e.g. a main dish for lunch and dinner. Shown under both.
    var alsoMeal: MealType? = nil
    var calories: Int = 0
    var protein: Int = 0
    var carbs: Int = 0
    var fat: Int = 0
    var healthScore: Int = 7

    static let nameLimit = 40
    static let shortNameLimit = 18

    /// What the widget shows: the short name if there is one.
    var widgetName: String {
        let short = shortName?.trimmingCharacters(in: .whitespaces) ?? ""
        return short.isEmpty ? name : short
    }

    /// Whether it belongs under this meal (its usual one, or the second).
    func fits(_ type: MealType) -> Bool { meal == type || alsoMeal == type }

    /// "Lunch" or "Lunch · Dinner".
    var mealsTitle: String { [meal, alsoMeal].compactMap { $0?.title }.joined(separator: " · ") }

    func logged(as type: MealType, at date: Date) -> Meal {
        Meal(date: date, type: type, title: name, transcript: "",
             items: [FoodItem(name: name, calories: calories, protein: protein, carbs: carbs, fat: fat)],
             healthScore: healthScore, dishID: id)
    }
}

/// One column of the My dishes widget.
struct DishColumn: Identifiable, Equatable {
    var meal: MealType
    var dishes: [Dish]
    var id: MealType { meal }
}
