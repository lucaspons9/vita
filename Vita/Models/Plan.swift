import Foundation

struct Plan: Equatable {
    var calories: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    /// Daily walking goal in meters.
    var walkMeters: Int
    /// Daily step goal.
    var stepGoal: Int
    var sleepHours: Double
    /// Active minutes from workouts per week (WHO recommends 150).
    var weeklyActiveMinutes: Int

    static func make(for p: UserProfile, focusSleep: Bool) -> Plan {
        // Mifflin-St Jeor
        let base = 10 * p.weightKg + 6.25 * p.heightCm - 5 * Double(p.age)
        let bmr: Double
        switch p.sex {
        case .male: bmr = base + 5
        case .female: bmr = base - 161
        case .other: bmr = base - 78
        }
        let tdee = bmr * p.activity.multiplier
        // 1 kg ≈ 7700 kcal
        let dailyDelta = p.weeklyChangeKg * 7700 / 7
        var kcal: Double
        switch p.goal {
        case .lose: kcal = tdee - dailyDelta
        case .maintain: kcal = tdee
        case .gain: kcal = tdee + dailyDelta
        }
        kcal = max(kcal, p.sex == .female ? 1200 : 1400)
        // In a busy period, keep calories at maintenance: dieting hurts sleep.
        if focusSleep && p.goal == .lose { kcal = max(kcal, tdee - 250) }

        var protein = p.weightKg * (p.goal == .maintain ? 1.6 : 2.0)
        // Your own calorie goal wins, and protein, carbs and fat move with it.
        if let own = p.calorieGoal {
            protein *= Double(own) / kcal
            kcal = Double(own)
        }
        let fat = kcal * 0.28 / 9
        let carbs = max(0, (kcal - protein * 4 - fat * 9) / 4)

        // Walking goal in meters (about 0.75 m a step: 7,000 steps ≈ 5 km).
        var walk: Int
        switch p.activity {
        case .low: walk = 5000
        case .medium: walk = 6000
        case .high: walk = 7500
        }
        if p.goal == .lose { walk += 1000 }
        if p.priority == .activity { walk += 750 }
        if focusSleep { walk = min(walk, 4500) }
        let steps = p.stepGoal ?? Self.steps(forMeters: walk)
        // The distance goal (widgets, score) follows a step goal of your own.
        if p.stepGoal != nil { walk = Int((Double(steps) / Double(stepsPerKm) * 1000).rounded()) }

        var sleep: Double = p.age < 18 ? 9 : 8
        if focusSleep { sleep += 0.5 }

        var active = p.weeklyActiveGoal ?? recommendedActiveMinutes(for: p)
        if focusSleep { active = min(active, 90) }

        return Plan(calories: p.calorieGoal ?? Int(kcal.rounded() / 10) * 10,
                    protein: Int(protein.rounded()),
                    carbs: Int(carbs.rounded()),
                    fat: Int(fat.rounded()),
                    walkMeters: walk,
                    stepGoal: steps,
                    sleepHours: p.sleepGoal ?? sleep,
                    weeklyActiveMinutes: active)
    }

    /// What the goals would be without your own choices, e.g. for "reset to recommended".
    static func recommended(for p: UserProfile, focusSleep: Bool = false) -> Plan {
        var p = p
        p.calorieGoal = nil
        p.stepGoal = nil
        p.sleepGoal = nil
        p.weeklyActiveGoal = nil
        return make(for: p, focusSleep: focusSleep)
    }

    static let stepsPerKm = 1400

    /// A walking distance as steps, to the nearest 500.
    static func steps(forMeters meters: Int) -> Int {
        Int((Double(meters) / 1000 * Double(stepsPerKm) / 500).rounded()) * 500
    }

    /// Slider ranges and steps for the goals.
    static let calorieGoalRange = 1200...5000, calorieGoalStep = 50
    static let stepGoalRange = 2000...20_000, stepGoalStep = 500
    static let sleepGoalRange = 6.0...10.0, sleepGoalStep = 0.25
    static let weeklyActiveGoalRange = 30...600, weeklyActiveGoalStep = 10

    static let activeMinuteOptions = [60, 90, 120, 150, 200, 250, 300]

    /// WHO's 150 min a week, a bit more when losing weight or when moving more is the priority.
    static func recommendedActiveMinutes(for p: UserProfile) -> Int {
        p.goal == .lose || p.priority == .activity ? 200 : 150
    }

    /// Weeks to reach a goal of `deltaKg`, used for the pace screen.
    static func weeksTo(deltaKg: Double, pace: Double) -> Int {
        guard pace > 0 else { return 0 }
        return Int((deltaKg / pace).rounded(.up))
    }
}
