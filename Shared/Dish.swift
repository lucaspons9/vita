import Foundation

/// A dish you eat often ("Ham and cheese sandwich"), estimated once and logged in one tap.
struct Dish: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    /// Optional short name for the widget buttons, e.g. "Sandwich".
    var shortName: String? = nil
    /// The meal it usually is; it can still be shown under (and logged as) any meal.
    var meal: MealType
    /// Other meals it's also eaten as (a yogurt for breakfast or a snack). Optional so older saved dishes still load.
    var alsoFor: [MealType]? = nil
    var calories: Int = 0
    var protein: Int = 0
    var carbs: Int = 0
    var fat: Int = 0
    var healthScore: Int = 7

    static let nameLimit = 40
    static let shortNameLimit = 18

    /// Every meal it's listed under, in the usual meal order.
    var meals: [MealType] {
        get { MealType.allCases.filter { $0 == meal || (alsoFor ?? []).contains($0) } }
        set {
            let ordered = MealType.allCases.filter(newValue.contains)
            guard let first = ordered.first else { return }
            meal = first
            alsoFor = ordered.count > 1 ? Array(ordered.dropFirst()) : nil
        }
    }

    func fits(_ type: MealType) -> Bool { meal == type || (alsoFor ?? []).contains(type) }

    /// What the widget shows: the short name if there is one.
    var widgetName: String {
        let short = shortName?.trimmingCharacters(in: .whitespaces) ?? ""
        return short.isEmpty ? name : short
    }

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
