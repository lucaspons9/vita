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
    var mealsToday: Int = 0
    /// Calories of the last 7 days, oldest first, today last.
    var foodWeek: [Int] = []
    /// Walking + running distance today, in km (Apple Health), and the daily goal in km.
    var walkedKm: Double = 0
    var walkGoalKm: Double = 6

    // This week so far (Monday → now) against last week up to the same moment, for the Quick log widget.
    /// Days of this week so far, today included (Monday = 1).
    var weekDaysSoFar: Int = 1
    /// Nights of this week so far, by the morning you woke up (Monday first, last night last); 0 = nothing recorded.
    var sleepThisWeek: [Double] = []
    /// Average night over the same nights last week.
    var sleepLastWeekAvg: Double?
    /// Walked this week so far, in km, and last week up to the same weekday and time.
    var walkWeekKm: Double = 0
    var walkLastWeekKm: Double?
    /// Workout minutes last week up to the same weekday and time.
    var workoutLastWeekMinutes: Int?

    /// Home's top card, for the Summary widget. Optional so snapshots saved before it still load.
    var summary: Summary?

    struct Summary: Codable, Equatable {
        var bandPaired: Bool
        /// Last night's score, 0–100, and its word ("Good") or why there's none.
        var nightScore: Int?
        var nightNote: String
        /// "low", "fair", "good" or "great".
        var nightLevel: String?
        var steps: Int?
        var stepGoal: Int
        /// The coach's two lines.
        var good: String?
        var next: String?
    }

    /// For the lock screen widgets. Optional so snapshots saved before them still load.
    var food: Food?
    var night: Night?

    struct Food: Codable, Equatable {
        /// The goal you follow is protein rather than calories.
        var followsProtein: Bool
        var protein: Int
        var proteinGoal: Int
        /// Daily average of the goal you follow over the days you logged in the 7 before today.
        var weekAverage: Int?
    }

    struct Night: Codable, Equatable {
        struct Stretch: Codable, Equatable {
            /// 0 awake, 1 REM, 2 light, 3 deep.
            var stage: Int
            var minutes: Double
        }
        /// The morning you woke up.
        var day: Date
        var hours: Double
        var score: Int?
        var stretches: [Stretch]
        var weekAverageHours: Double?
    }

    /// Average night this week (nights with something recorded).
    var sleepWeekAvg: Double? {
        let nights = sleepThisWeek.filter { $0 > 0 }
        return nights.isEmpty ? nil : nights.reduce(0, +) / Double(nights.count)
    }
    /// Hours: this week's average night minus last week's.
    var sleepWeekDelta: Double? {
        guard let now = sleepWeekAvg, let before = sleepLastWeekAvg else { return nil }
        return now - before
    }
    /// km a day, this week so far.
    var walkWeekAvgKm: Double { walkWeekKm / Double(max(weekDaysSoFar, 1)) }
    /// km a day against last week at the same point.
    var walkWeekDeltaKm: Double? {
        walkLastWeekKm.map { (walkWeekKm - $0) / Double(max(weekDaysSoFar, 1)) }
    }
    var workoutWeekDelta: Int? { workoutLastWeekMinutes.map { weekWorkoutMinutes - $0 } }

    var lastNight: Double { sleepWeek.last ?? sleepHours }

    /// Today's calories and meals; 0 once the snapshot is from an earlier day (after midnight, before the app
    /// has updated it), so yesterday's food never shows as today's.
    var caloriesLoggedToday: Int { Calendar.current.isDateInToday(updatedAt) ? calories : 0 }
    var mealsLoggedToday: Int { Calendar.current.isDateInToday(updatedAt) ? mealsToday : 0 }

    mutating func setLastNight(_ hours: Double, source: SleepSource) {
        if sleepWeek.isEmpty { sleepWeek = [hours] } else { sleepWeek[sleepWeek.count - 1] = hours }
        if sleepThisWeek.isEmpty { sleepThisWeek = [hours] } else { sleepThisWeek[sleepThisWeek.count - 1] = hours }
        sleepHours = hours
        sleepSource = source
    }

    var calorieProgress: Double { calorieGoal > 0 ? min(Double(calories) / Double(calorieGoal), 1) : 0 }
    var stepProgress: Double { stepGoal > 0 ? min(Double(steps) / Double(stepGoal), 1) : 0 }
    var walkProgress: Double { walkGoalKm > 0 ? min(walkedKm / walkGoalKm, 1) : 0 }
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
        mealsToday: 2,
        foodWeek: [2050, 2300, 1900, 2150, 2600, 2000, 2100],
        walkedKm: 4.6, walkGoalKm: 6,
        weekDaysSoFar: 4, sleepThisWeek: [7.5, 7.0, 7.6, 7.5], sleepLastWeekAvg: 7.1,
        walkWeekKm: 20.4, walkLastWeekKm: 17.2, workoutLastWeekMinutes: 95,
        summary: Summary(bandPaired: true, nightScore: 75, nightNote: "Good", nightLevel: "good",
                         steps: 6400, stepGoal: 8000,
                         good: "A good night's sleep helped", next: "Have protein at lunch")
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
