import Foundation

enum AppGroup {
    static let id = "group.com.lucaspons.vita"
    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }
}

struct WidgetSnapshot: Codable, Equatable {
    var calories: Int
    var calorieGoal: Int
    var steps: Int
    var stepGoal: Int
    var sleepHours: Double
    var sleepGoal: Double
    var nextTitle: String
    var nextDetail: String
    var focusSleep: Bool
    var score: VitaScore
    var weekDelta: Int?
    var updatedAt: Date

    enum SleepSource: String, Codable {
        /// Apple Health (Watch, iPhone sleep schedule).
        case measured
        /// Entered in the app or saved from the widget.
        case saved
        /// Nothing recorded: the usual bed → wake time is assumed.
        case assumed
    }

    /// The last 7 nights, oldest first; the last one is last night.
    var sleepWeek: [Double] = []
    var sleepSource: SleepSource = .assumed
    var weekWorkoutMinutes: Int = 0
    var weekWorkoutGoal: Int = 150
    var weightKg: Double = 72
    var lastActivity: String?
    var lastActivityAt: Date?
    /// Food today from logged meals, and the not-yet-scaled usual meals assumed for the rest.
    var loggedCalories: Int = 0
    var usualCaloriesToday: Int = 0
    var usualDaySet: Bool = false
    /// Calories of the last 7 days, oldest first, today last (today as of the snapshot).
    var foodWeek: [Int] = []

    /// Today's calories with a −/+ percentage applied to the usual part.
    func caloriesToday(percent: Int) -> Int {
        loggedCalories + Int((Double(usualCaloriesToday) * Double(100 + percent) / 100).rounded())
    }

    var lastNight: Double { sleepWeek.last ?? sleepHours }

    mutating func setLastNight(_ hours: Double, source: SleepSource) {
        if sleepWeek.isEmpty { sleepWeek = [hours] } else { sleepWeek[sleepWeek.count - 1] = hours }
        sleepHours = hours
        sleepSource = source
    }

    var calorieProgress: Double { calorieGoal > 0 ? min(Double(calories) / Double(calorieGoal), 1) : 0 }
    var stepProgress: Double { stepGoal > 0 ? min(Double(steps) / Double(stepGoal), 1) : 0 }
    var sleepProgress: Double { sleepGoal > 0 ? min(sleepHours / sleepGoal, 1) : 0 }

    static let placeholder = WidgetSnapshot(
        calories: 1240, calorieGoal: 2100,
        steps: 6400, stepGoal: 8000,
        sleepHours: 7.2, sleepGoal: 8,
        nextTitle: "Lunch in 30 min",
        nextDetail: "Aim for ~650 kcal, protein first",
        focusSleep: false,
        score: VitaScore(sleep: 90, activity: 72, food: 84, total: 82), weekDelta: 6,
        updatedAt: .now,
        sleepWeek: [7.5, 6.8, 8.1, 7.2, 6.4, 8.0, 7.2], sleepSource: .measured,
        weekWorkoutMinutes: 75, weekWorkoutGoal: 150, weightKg: 72,
        loggedCalories: 450, usualCaloriesToday: 1650, usualDaySet: true,
        foodWeek: [2050, 2300, 1900, 2150, 2600, 2000, 2100]
    )

    private static let key = "widgetSnapshot"

    static func load() -> WidgetSnapshot? {
        guard let data = AppGroup.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            AppGroup.defaults.set(data, forKey: Self.key)
        }
    }
}
