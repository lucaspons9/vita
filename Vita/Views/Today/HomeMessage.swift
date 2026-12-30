import Foundation

/// The hero's two short lines: what went well, and what to do next given the time of day.
struct HomeMessage: Equatable {
    struct Input {
        var isToday: Bool
        /// Hour of the day now.
        var hour: Int
        var recovery: Recovery.Level?
        var recoveryFactor: String?
        /// 0 when unknown.
        var sleepHours: Double
        var sleepGoal: Double
        var steps: Int?
        var stepGoal: Int
        var calories: Int
        var calorieGoal: Int
        var protein: Int
        var proteinGoal: Int
        var meals: Int
        var workoutMinutes: Int
    }

    var good: String?
    var next: String?

    init(_ i: Input) {
        good = Self.wentWell(i)
        next = i.isToday ? Self.suggestion(i) : Self.missed(i)
    }

    private static func wentWell(_ i: Input) -> String? {
        let steps = i.steps ?? 0
        if let level = i.recovery, level == .good || level == .great {
            if let factor = i.recoveryFactor, factor.contains("above") || factor.contains("lower") || factor.contains("helped") {
                return factor
            }
            return "Last night was \(level.title.lowercased())"
        }
        if steps >= i.stepGoal { return "Step goal done" }
        if i.workoutMinutes > 0 { return "Workout done" }
        if i.sleepHours >= i.sleepGoal - 0.25 { return "You slept well" }
        if i.protein >= i.proteinGoal * 9 / 10, i.proteinGoal > 0 { return "Protein on target" }
        // Ahead of an even pace from 8 AM to 10 PM.
        if i.isToday, i.hour >= 11, steps > i.stepGoal * min(i.hour - 8, 14) / 14 { return "Good pace on steps" }
        if i.meals >= 2 { return "Your meals are logged" }
        return nil
    }

    private static func suggestion(_ i: Input) -> String {
        let steps = i.steps
        let left = max(i.stepGoal - (steps ?? 0), 0)
        // About 100 steps a minute.
        let walk = min(max((left / 100 + 4) / 5 * 5, 10), 60)
        let shortNight = i.sleepHours > 0 && i.sleepHours < i.sleepGoal - 0.75
        if i.recovery == .low, i.hour < 19 { return "Take it easy today" }
        switch i.hour {
        case ..<4:
            return "Time to sleep"
        case ..<11:
            if i.meals == 0 { return "Start with some protein at breakfast" }
            if shortNight { return "Aim for an earlier night" }
            return "A short walk gets your steps going"
        case ..<15:
            if i.protein < i.proteinGoal * 2 / 5 { return "Have protein at lunch" }
            if let steps, steps < i.stepGoal * 2 / 5 { return "A walk after lunch helps" }
            return "Keep it up this afternoon"
        case ..<19:
            if steps != nil, left > i.stepGoal * 2 / 5 { return "A \(walk) min walk gets you closer" }
            if i.meals == 0 { return "Log what you ate" }
            if i.protein < i.proteinGoal * 3 / 5 { return "Add protein with dinner" }
            return "Nicely on track for tonight"
        default:
            if i.calories > i.calorieGoal * 11 / 10 { return "Keep the rest of the evening light" }
            if i.meals == 0 { return "Log what you ate" }
            if i.protein < i.proteinGoal * 4 / 5 { return "Some protein at dinner would help" }
            if steps != nil, left > 0, left <= 2500 { return "A short walk finishes your steps" }
            if shortNight { return "Aim for an early night" }
            return "Wind down and sleep on time"
        }
    }

    private static func missed(_ i: Input) -> String? {
        if i.sleepHours > 0, i.sleepHours < i.sleepGoal - 0.75 { return "Sleep was short" }
        if let steps = i.steps, steps < i.stepGoal { return "\((i.stepGoal - steps).formatted()) steps short of the goal" }
        if i.meals == 0 { return "No food logged" }
        if i.protein < i.proteinGoal * 4 / 5 { return "Protein was low" }
        return nil
    }
}
