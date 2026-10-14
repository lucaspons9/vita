import Foundation

struct Plan: Equatable {
    var calories: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var steps: Int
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

        var steps: Int
        switch p.activity {
        case .low: steps = 7000
        case .medium: steps = 8500
        case .high: steps = 10000
        }
        if p.goal == .lose { steps += 1500 }
        if p.priority == .activity { steps += 1000 }
        if focusSleep { steps = min(steps, 6000) }

        var sleep: Double = p.age < 18 ? 9 : 8
        if focusSleep { sleep += 0.5 }

        var active = 150
        if p.goal == .lose { active = 200 } else if p.goal == .gain { active = 180 }
        if p.priority == .activity { active += 30 }
        if focusSleep { active = 90 }

        return Plan(calories: Int(kcal.rounded() / 10) * 10,
                    protein: Int(protein.rounded()),
                    carbs: Int(carbs.rounded()),
                    fat: Int(fat.rounded()),
                    steps: steps,
                    sleepHours: sleep,
                    weeklyActiveMinutes: active)
    }

    /// Weeks to reach a goal of `deltaKg`, used for the pace screen.
    static func weeksTo(deltaKg: Double, pace: Double) -> Int {
        guard pace > 0 else { return 0 }
        return Int((deltaKg / pace).rounded(.up))
    }
}
