import Foundation

/// One meal of the usual day, described once and estimated by the food AI.
struct UsualMeal: Codable, Equatable, Identifiable {
    /// MealType raw value: breakfast, lunch, dinner or snack.
    var type: String
    var text: String = ""
    var calories: Int = 0
    var protein: Int = 0
    var carbs: Int = 0
    var fat: Int = 0
    var healthScore: Int = 7

    var id: String { type }
    var isSet: Bool { calories > 0 }
}

/// What a normal day of eating looks like. Days count as this unless meals are logged instead;
/// the day's −/+ percentage scales it.
struct UsualDay: Codable, Equatable {
    var meals: [UsualMeal]
    /// Days before this aren't assumed.
    var since: Date

    var calories: Int { meals.reduce(0) { $0 + $1.calories } }
    var isSet: Bool { meals.contains(where: \.isSet) }

    static let empty = UsualDay(meals: ["breakfast", "lunch", "dinner", "snack"].map { UsualMeal(type: $0) }, since: .now)
}
