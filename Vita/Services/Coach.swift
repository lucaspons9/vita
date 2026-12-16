import SwiftUI

struct Suggestion: Identifiable, Equatable {
    enum Kind { case meal, walk, sleep, focus, workout }
    var id: String { title }
    var kind: Kind
    var symbol: String
    var color: Color
    var title: String
    var detail: String
    /// The meal to log when acting on a meal suggestion.
    var meal: MealType? = nil
    /// One of your dishes picked for that meal, logged in one tap from Home.
    var dish: Dish? = nil
}

/// Turns the current state into a short, prioritised list of things to do.
enum Coach {
    struct Context {
        var profile: UserProfile
        var plan: Plan
        var focusSleep: Bool
        var caloriesToday: Int
        var proteinToday: Int
        var loggedTypes: Set<MealType>
        /// Walked today, in meters.
        var walkMeters: Int
        var lastNightSleep: Double
        var daysWithoutWorkout: Int = 0
        var workedOutToday = false
        var now: Date = .now
        /// Your dishes, picked from for meal ideas.
        var dishes: [Dish] = []
        /// Meals logged today, so an idea isn't something you already ate.
        var mealsToday: [Meal] = []
    }

    static func suggestions(_ c: Context) -> [Suggestion] {
        var out: [Suggestion] = []
        if let meal = mealSuggestion(c) { out.append(meal) }
        if let sleep = sleepSuggestion(c) { out.append(sleep) }
        if let workout = workoutSuggestion(c) { out.append(workout) }
        if let walk = walkSuggestion(c) { out.append(walk) }
        if out.isEmpty {
            out.append(Suggestion(kind: .focus, symbol: "checkmark.circle.fill", color: Palette.steps,
                                  title: "You're on track", detail: "Nothing to fix right now. Keep it up."))
        }
        // In a busy period, sleep always comes first.
        if c.focusSleep, let i = out.firstIndex(where: { $0.kind == .sleep }) {
            out.insert(out.remove(at: i), at: 0)
        }
        return out
    }

    /// The one thing for Home's "Next up": mostly food. Sleep comes first in a busy week; a meal that's due (within
    /// two hours) next; when food is on track, more sleep, a workout or a walk; then any meal; else "on track".
    static func nextUp(_ c: Context) -> Suggestion {
        let all = suggestions(c)
        if c.focusSleep, let sleep = all.first(where: { $0.kind == .sleep }) { return sleep }
        let meal = all.first { $0.kind == .meal }
        if let meal, let next = nextMeal(after: c.now, profile: c.profile, logged: c.loggedTypes),
           next.1 - c.now.minutesSinceMidnight <= 120 { return meal }
        if let other = all.first(where: { [.sleep, .workout, .walk].contains($0.kind) }) { return other }
        return meal ?? all[0]
    }

    // MARK: Meals

    static func nextMeal(after now: Date, profile p: UserProfile, logged: Set<MealType>) -> (MealType, Int)? {
        let m = now.minutesSinceMidnight
        let schedule: [(MealType, Int)] = [(.breakfast, p.breakfastMinutes), (.lunch, p.lunchMinutes), (.dinner, p.dinnerMinutes)]
        // The next meal not logged yet whose window (until 90 min after) hasn't passed.
        return schedule.first { !logged.contains($0.0) && m < $0.1 + 90 }
    }

    static func targetCalories(for type: MealType, plan: Plan) -> Int {
        Int((Double(plan.calories) * type.share / 10).rounded()) * 10
    }

    static func idea(for type: MealType, goal: Goal, focusSleep: Bool, day: Int) -> String {
        let ideas: [String]
        switch type {
        case .breakfast:
            ideas = goal == .gain
                ? ["Oats with banana, peanut butter and milk", "3 eggs, toast and an avocado", "Greek yogurt, granola and honey"]
                : ["Greek yogurt with berries and a few nuts", "2 eggs on wholegrain toast + fruit", "Oats with berries and a scoop of protein"]
        case .lunch:
            ideas = goal == .lose
                ? ["Big salad with chicken, chickpeas and olive oil", "Lentil soup + a piece of fruit", "Tuna, rice and lots of veggies"]
                : ["Chicken, rice and vegetables", "Salmon bowl with quinoa and avocado", "Wholegrain wrap with turkey and salad"]
        case .dinner:
            ideas = focusSleep
                ? ["Salmon, sweet potato and greens — carbs help you sleep", "Turkey, rice and veggies, light and early", "Warm lentil stew with yogurt"]
                : (goal == .lose
                    ? ["White fish with roasted vegetables", "Omelette with spinach and a side salad", "Chicken stir-fry, light on the rice"]
                    : ["Salmon, potatoes and greens", "Pasta with chicken and tomato", "Steak, rice and a big salad"])
        case .snack:
            ideas = ["An apple and a handful of almonds", "Greek yogurt", "Hummus with carrots"]
        }
        return ideas[day % ideas.count]
    }

    private static func mealSuggestion(_ c: Context) -> Suggestion? {
        guard let next = nextMeal(after: c.now, profile: c.profile, logged: c.loggedTypes) else {
            let left = c.plan.calories - c.caloriesToday
            guard left > 250, c.now.minutesSinceMidnight < c.profile.bedMinutes - 120 else { return nil }
            if let dish = pickDish(for: .snack, target: min(targetCalories(for: .snack, plan: c.plan), left), c) {
                return Suggestion(kind: .meal, symbol: MealType.snack.symbol, color: Palette.food,
                                  title: "\(left) kcal left today", detail: "~\(dish.calories) kcal · \(dish.name)",
                                  meal: .snack, dish: dish)
            }
            return Suggestion(kind: .meal, symbol: MealType.snack.symbol, color: Palette.food,
                              title: "\(left) kcal left today",
                              detail: "A light snack works: \(idea(for: .snack, goal: c.profile.goal, focusSleep: c.focusSleep, day: day(c.now)).lowercased()).",
                              meal: .snack)
        }
        let (type, minutes) = next
        let delta = minutes - c.now.minutesSinceMidnight
        let when: String
        // Meal times aren't something you set any more, so no clock times here.
        when = delta > 0 ? "\(type.title) next" : "Time for \(type.title.lowercased())"

        let remaining = max(c.plan.calories - c.caloriesToday, 0)
        let target = min(targetCalories(for: type, plan: c.plan), max(remaining, 200))
        if let dish = pickDish(for: type, target: target, c) {
            return Suggestion(kind: .meal, symbol: type.symbol, color: Palette.food,
                              title: when, detail: "~\(dish.calories) kcal · \(dish.name)", meal: type, dish: dish)
        }
        let idea = idea(for: type, goal: c.profile.goal, focusSleep: c.focusSleep, day: day(c.now))
        return Suggestion(kind: .meal, symbol: type.symbol, color: Palette.food,
                          title: when, detail: "~\(target) kcal · \(idea)", meal: type)
    }

    /// Protein to aim for at this meal: its share of the day's, but no more than what's still missing.
    static func targetProtein(for type: MealType, plan: Plan, proteinToday: Int) -> Int {
        min(Int((Double(plan.protein) * type.share).rounded()), max(plan.protein - proteinToday, 0))
    }

    /// One of your dishes for this meal: calories close to `target`, enough protein when you're short on it, a
    /// different one from day to day, and never one you already ate today. nil when none fits.
    static func pickDish(for type: MealType, target: Int, _ c: Context) -> Dish? {
        let eatenIDs = Set(c.mealsToday.compactMap(\.dishID))
        let eatenTitles = Set(c.mealsToday.map { $0.title.lowercased() })
        let options = c.dishes.filter {
            $0.fits(type) && $0.calories > 0 && !eatenIDs.contains($0.id) && !eatenTitles.contains($0.name.lowercased())
        }
        guard !options.isEmpty else { return nil }
        let protein = targetProtein(for: type, plan: c.plan, proteinToday: c.proteinToday)
        // Lower is better: the share the calories are off by, plus half the share of protein missing.
        func miss(_ d: Dish) -> Double {
            let kcal = Double(abs(d.calories - target)) / Double(max(target, 100))
            let short = protein > 0 ? Double(max(protein - d.protein, 0)) / Double(protein) : 0
            return kcal + short * 0.5
        }
        let scored: [(dish: Dish, miss: Double)] = options.map { (dish: $0, miss: miss($0)) }
        let ranked = scored.sorted { a, b in
            if a.miss != b.miss { return a.miss < b.miss }
            return a.dish.name < b.dish.name
        }
        // The good ones (close to the best), rotated by day.
        let best = ranked[0].miss
        let good: [Dish] = ranked.prefix(3).filter { $0.miss <= best + 0.2 }.map { $0.dish }
        return good[day(c.now) % good.count]
    }

    // MARK: Sleep

    /// The earlier of the usual bedtime and the one the sleep goal needs.
    static func bedtime(for p: UserProfile, plan: Plan) -> Int {
        let needed = Int(plan.sleepHours * 60) + 15
        let usual = (p.wakeMinutes - p.bedMinutes + 24 * 60) % (24 * 60)
        let m = p.wakeMinutes - max(needed, usual)
        return (m + 24 * 60) % (24 * 60)
    }

    private static func sleepSuggestion(_ c: Context) -> Suggestion? {
        let now = c.now.minutesSinceMidnight
        let bed = bedtime(for: c.profile, plan: c.plan)
        let toBed = (bed - now + 24 * 60) % (24 * 60)
        if toBed <= 60 {
            return Suggestion(kind: .sleep, symbol: "moon.zzz.fill", color: Palette.sleep,
                              title: "Wind down", detail: "Lights low and screens off — bed at \(bed.clockString).")
        }
        if c.lastNightSleep > 0, c.lastNightSleep < c.plan.sleepHours - 0.5 {
            let debt = c.plan.sleepHours - c.lastNightSleep
            return Suggestion(kind: .sleep, symbol: "bed.double.fill", color: Palette.sleep,
                              title: "You slept \(formatHours(c.lastNightSleep))",
                              detail: "\(formatHours(debt)) short. Go to bed by \(bed.clockString) and skip caffeine after 2 PM.")
        }
        if c.focusSleep {
            return Suggestion(kind: .sleep, symbol: "moon.fill", color: Palette.sleep,
                              title: "Busy period: protect your sleep",
                              detail: "Bed at \(bed.clockString). Sleep is what keeps you sharp this week.")
        }
        return nil
    }

    // MARK: Walking

    /// Meters behind the pace needed to hit today's walking goal, or nil when on track or outside the active window.
    static func walkGap(meters: Int, plan: Plan, profile p: UserProfile, now date: Date) -> Int? {
        let now = date.minutesSinceMidnight
        let start = p.wakeMinutes + 60
        let end = max(p.bedMinutes - 120, start + 60)
        guard now > start + 120, now < end else { return nil }
        let expected = Double(plan.walkMeters) * Double(now - start) / Double(end - start)
        let behind = Int(expected) - meters
        return behind > 750 ? behind : nil
    }

    private static func walkSuggestion(_ c: Context) -> Suggestion? {
        guard let behind = walkGap(meters: c.walkMeters, plan: c.plan, profile: c.profile, now: c.now) else { return nil }
        // About 12 min a km.
        let minutes = max(10, Int((Double(behind) / 1000 * 12 / 5).rounded(.up)) * 5)
        let left = max(c.plan.walkMeters - c.walkMeters, behind)
        let detail = c.focusSleep
            ? "Even a 10 min walk after your next meal helps you focus and sleep."
            : "\(formatMeters(left)) left today. A \(minutes) min walk closes the gap."
        return Suggestion(kind: .walk, symbol: "figure.walk", color: Palette.steps,
                          title: "\(formatMeters(behind)) behind on walking", detail: detail)
    }

    // MARK: Workouts

    static let workoutGapDays = 3

    /// When to suggest moving: two hours before dinner, else 6 PM.
    static func workoutSlot(_ p: UserProfile) -> Int {
        let beforeDinner = p.dinnerMinutes - 120
        return beforeDinner > p.wakeMinutes + 180 ? beforeDinner : 18 * 60
    }

    private static func workoutSuggestion(_ c: Context) -> Suggestion? {
        guard c.daysWithoutWorkout >= workoutGapDays, !c.workedOutToday else { return nil }
        let slot = workoutSlot(c.profile)
        let minutes = c.focusSleep ? 15 : 20
        let detail = c.now.minutesSinceMidnight < slot
            ? "A \(minutes) min walk at \(slot.clockString) fits before dinner."
            : "A \(minutes) min walk after dinner still counts."
        return Suggestion(kind: .workout, symbol: "figure.run", color: Palette.steps,
                          title: "No workout in \(c.daysWithoutWorkout) days", detail: detail)
    }

    // MARK: Helpers

    static func formatHours(_ h: Double) -> String {
        let total = Int((h * 60).rounded())
        return total % 60 == 0 ? "\(total / 60)h" : "\(total / 60)h \(total % 60)m"
    }

    private static func day(_ date: Date) -> Int {
        Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 0
    }
}
