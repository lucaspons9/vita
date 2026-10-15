import Foundation

/// One 0–100 number for the day, built from sleep, activity and food.
struct VitaScore: Codable, Equatable {
    enum Part: String, Codable, CaseIterable { case sleep, activity, food }

    var sleep: Int?
    var activity: Int?
    var food: Int?
    var total: Int

    func value(_ part: Part) -> Int? {
        switch part {
        case .sleep: sleep
        case .activity: activity
        case .food: food
        }
    }

    /// Parts the day has data for.
    var partCount: Int { Part.allCases.filter { value($0) != nil }.count }
    var missingParts: [Part] { Part.allCases.filter { value($0) == nil } }

    /// The part pulling the score down the most, if one is clearly behind.
    var weakest: Part? {
        let parts = Part.allCases.compactMap { p in value(p).map { (p, $0) } }
        guard let worst = parts.min(by: { $0.1 < $1.1 }), worst.1 < 80 else { return nil }
        return worst.0
    }

    struct Input {
        var sleepHours: Double
        var sleepGoal: Double
        var steps: Int
        var stepGoal: Int
        var calories: Int
        var calorieGoal: Int
        var protein: Int
        var proteinGoal: Int
        /// Average 1–10 health score of the day's meals.
        var mealHealth: Double?
        /// 0 at wake-up, 1 at bedtime (1 for past days).
        var dayProgress: Double
        var focusSleep: Bool
        var workoutMinutes: Int = 0
        /// Minutes that make a full workout day (weekly goal spread over 5 days).
        var workoutTarget: Int = 0
    }

    static func make(_ i: Input) -> VitaScore {
        let sleep: Int? = i.sleepHours > 0 && i.sleepGoal > 0 ? pct(i.sleepHours / i.sleepGoal) : nil

        // Steps are judged against the pace expected by now, so mornings aren't punished.
        let expectedSteps = Double(i.stepGoal) * max(i.dayProgress, 0.15)
        let stepActivity: Int? = i.stepGoal > 0 && (i.steps > 0 || i.dayProgress >= 0.5)
            ? pct(Double(i.steps) / expectedSteps) : nil
        // A gym or swim day with few steps still counts: take whichever is better.
        let workoutActivity: Int? = i.workoutMinutes > 0 && i.workoutTarget > 0
            ? pct(Double(i.workoutMinutes) / Double(i.workoutTarget)) : nil
        let activity = [stepActivity, workoutActivity].compactMap { $0 }.max()

        var food: Int?
        if i.calories > 0, i.calorieGoal > 0 {
            let ratio = Double(i.calories) / Double(i.calorieGoal)
            // Within ±10% of the goal is perfect; during the day only overshooting counts against you.
            let miss = i.dayProgress >= 1 ? abs(ratio - 1) : max(ratio - 1, 0)
            let calorieScore = 1 - max(miss - 0.1, 0) * 2.5
            let expectedProtein = Double(i.proteinGoal) * max(i.dayProgress, 0.3)
            let proteinScore = i.proteinGoal > 0 ? Double(i.protein) / expectedProtein : 1
            let health = (i.mealHealth ?? 7) / 10
            food = pct(clamp(calorieScore) * 0.5 + clamp(proteinScore) * 0.2 + clamp(health) * 0.3)
        }

        // In a busy period sleep counts double.
        let weighted: [(Int?, Double)] = [(sleep, i.focusSleep ? 2 : 1), (activity, 1), (food, 1)]
        let present = weighted.compactMap { score, weight in score.map { (Double($0), weight) } }
        let weightSum = present.reduce(0) { $0 + $1.1 }
        let total = weightSum > 0 ? Int((present.reduce(0) { $0 + $1.0 * $1.1 } / weightSum).rounded()) : 0
        return VitaScore(sleep: sleep, activity: activity, food: food, total: total)
    }

    private static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    private static func pct(_ x: Double) -> Int { Int((clamp(x) * 100).rounded()) }
}
