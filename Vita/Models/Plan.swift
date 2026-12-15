import Foundation

struct Plan: Equatable {
    var calories: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    /// Daily walking goal in meters.
    var walkMeters: Int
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

        let protein = p.weightKg * (p.goal == .maintain ? 1.6 : 2.0)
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

        var sleep: Double = p.age < 18 ? 9 : 8
        if focusSleep { sleep += 0.5 }

        var active = p.weeklyActiveGoal ?? recommendedActiveMinutes(for: p)
        if focusSleep { active = min(active, 90) }

        return Plan(calories: Int(kcal.rounded() / 10) * 10,
                    protein: Int(protein.rounded()),
                    carbs: Int(carbs.rounded()),
                    fat: Int(fat.rounded()),
                    walkMeters: walk,
                    sleepHours: sleep,
                    weeklyActiveMinutes: active)
    }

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
