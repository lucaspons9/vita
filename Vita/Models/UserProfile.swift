import Foundation

enum Sex: String, Codable, CaseIterable, Identifiable {
    case male, female, other
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .male: "figure.stand"
        case .female: "figure.stand.dress"
        case .other: "circle.grid.2x2"
        }
    }
}

enum Goal: String, Codable, CaseIterable, Identifiable {
    case lose, maintain, gain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .lose: "Lose weight"
        case .maintain: "Maintain"
        case .gain: "Gain weight"
        }
    }
    var symbol: String {
        switch self {
        case .lose: "arrow.down"
        case .maintain: "minus"
        case .gain: "arrow.up"
        }
    }
}

enum Activity: String, Codable, CaseIterable, Identifiable {
    case low, medium, high
    var id: String { rawValue }
    var title: String {
        switch self {
        case .low: "0-2"
        case .medium: "3-5"
        case .high: "6+"
        }
    }
    var subtitle: String {
        switch self {
        case .low: "Workouts now and then"
        case .medium: "A few workouts per week"
        case .high: "Dedicated athlete"
        }
    }
    var symbol: String {
        switch self {
        case .low: "circle.fill"
        case .medium: "circle.grid.3x3.fill"
        case .high: "flame.fill"
        }
    }
    /// Shown on the You page, where the bare "0-2" reads like a workout goal.
    var dailyTitle: String {
        switch self {
        case .low: "Lightly active"
        case .medium: "Active"
        case .high: "Very active"
        }
    }
    var multiplier: Double {
        switch self {
        case .low: 1.375
        case .medium: 1.55
        case .high: 1.725
        }
    }
}

enum Priority: String, Codable, CaseIterable, Identifiable {
    case balanced, sleep, food, activity
    var id: String { rawValue }
    var title: String {
        switch self {
        case .balanced: "A bit of everything"
        case .sleep: "Sleep better"
        case .food: "Eat better"
        case .activity: "Move more"
        }
    }
    var symbol: String {
        switch self {
        case .balanced: "circle.hexagongrid"
        case .sleep: "moon.fill"
        case .food: "fork.knife"
        case .activity: "figure.walk"
        }
    }
}

/// The food number you care about most. It leads the Food ring and card on Home and the Food page.
enum FoodFocus: String, Codable, CaseIterable, Identifiable {
    case calories, protein
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct UserProfile: Codable, Equatable {
    var sex: Sex = .male
    var birthDate: Date = Calendar.current.date(byAdding: .year, value: -28, to: .now) ?? .now
    var heightCm: Double = 175
    var weightKg: Double = 72
    var goal: Goal = .maintain
    var weeklyChangeKg: Double = 0.5
    var activity: Activity = .low
    var priority: Priority = .balanced
    var wakeMinutes: Int = 7 * 60 + 30
    var bedMinutes: Int = 23 * 60 + 30
    var breakfastMinutes: Int = 8 * 60 + 30
    var lunchMinutes: Int = 13 * 60 + 30
    var dinnerMinutes: Int = 20 * 60 + 30
    var usesMetric: Bool = Locale.current.measurementSystem == .metric
    /// Weekly workout minutes chosen by the user; nil means the recommendation for their goal.
    var weeklyActiveGoal: Int?
    /// Goals chosen by the user (You → Goals); nil means the one worked out from the profile.
    /// Optional, so profiles saved before they existed still load.
    var calorieGoal: Int?
    var stepGoal: Int?
    var sleepGoal: Double?
    /// Foods you don't eat (You → Foods you don't eat), e.g. "Pork", "Mushrooms". Optional in storage so
    /// profiles saved before it existed still load.
    var avoidFoodsSaved: [String]?
    /// Optional in storage so profiles saved before it existed still load.
    var foodFocusSaved: FoodFocus?

    var foodFocus: FoodFocus {
        get { foodFocusSaved ?? .calories }
        set { foodFocusSaved = newValue }
    }

    var avoidFoods: [String] {
        get { avoidFoodsSaved ?? [] }
        set { avoidFoodsSaved = newValue.isEmpty ? nil : newValue }
    }

    var age: Int {
        Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 30
    }
}

extension Int {
    /// Minutes since midnight -> "08:30"
    var clockString: String {
        let date = Calendar.current.date(bySettingHour: self / 60, minute: self % 60, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }
}

extension Date {
    var minutesSinceMidnight: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: self)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func todayAt(minutes: Int) -> Date { Date.now.at(minutes: minutes) }

    /// This date's day at the given minutes since midnight.
    func at(minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: self) ?? self
    }
}
