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

enum SleepQuality: String, Codable, CaseIterable {
    case poor, ok, great

    var title: String {
        switch self {
        case .poor: "Poor"
        case .ok: "OK"
        case .great: "Great"
        }
    }
}

/// Sleep entered by hand for nights Apple Health has nothing for. `day` is the morning you woke up ("yyyy-MM-dd").
struct SleepLog: Codable, Equatable {
    var day: String
    var hours: Double
    var quality: SleepQuality?
}
