import Foundation

enum MealType: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .dinner: "moon.stars.fill"
        case .snack: "carrot.fill"
        }
    }
    /// Share of the daily calorie target.
    var share: Double {
        switch self {
        case .breakfast: 0.25
        case .lunch: 0.35
        case .dinner: 0.30
        case .snack: 0.10
        }
    }
}

struct FoodItem: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var calories: Int
    var protein: Int
    var carbs: Int
    var fat: Int
}

struct Meal: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var type: MealType
    var title: String
    var transcript: String
    var items: [FoodItem]
    var healthScore: Int
    /// Set on meals logged from a saved dish, in older versions of the app.
    var dishID: UUID? = nil
    /// The meal's main components in a fixed English form ("chicken, rice, salad"), from the AI; nil on older meals.
    var standard: String? = nil

    var calories: Int { items.reduce(0) { $0 + $1.calories } }
    var protein: Int { items.reduce(0) { $0 + $1.protein } }
    var carbs: Int { items.reduce(0) { $0 + $1.carbs } }
    var fat: Int { items.reduce(0) { $0 + $1.fat } }
}

struct DayStat: Identifiable, Equatable {
    var date: Date
    var value: Double
    var id: Date { date }
}
