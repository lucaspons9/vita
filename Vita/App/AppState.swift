import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class AppState {
    var profile: UserProfile { didSet { persist() } }
    var hasOnboarded: Bool { didSet { persist() } }
    var focusSleep: Bool { didSet { persist(); refreshNudges() } }
    var notificationsOn: Bool { didSet { persist(); refreshNudges() } }
    var healthConnected: Bool { didSet { persist() } }
    var openAIKey: String { didSet { persist() } }
    var meals: [Meal] { didSet { persist() } }

    var stepsHistory: [DayStat] = []
    var sleepHistory: [DayStat] = []

    let health = HealthManager()
    let isDemo: Bool

    private let defaults = AppGroup.defaults

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-reset") {
            for key in ["profile", "hasOnboarded", "focusSleep", "notificationsOn", "healthConnected", "openAIKey", "meals"] {
                AppGroup.defaults.removeObject(forKey: key)
            }
        }
        isDemo = args.contains("-demo")
        let d = AppGroup.defaults
        profile = d.data(forKey: "profile").flatMap { try? JSONDecoder().decode(UserProfile.self, from: $0) } ?? UserProfile()
        meals = d.data(forKey: "meals").flatMap { try? JSONDecoder().decode([Meal].self, from: $0) } ?? []
        hasOnboarded = d.bool(forKey: "hasOnboarded")
        focusSleep = d.bool(forKey: "focusSleep")
        notificationsOn = d.bool(forKey: "notificationsOn")
        healthConnected = d.bool(forKey: "healthConnected")
        let bundledKey = (Bundle.main.object(forInfoDictionaryKey: "OPENAI_API_KEY") as? String) ?? ""
        openAIKey = d.string(forKey: "openAIKey") ?? (bundledKey.hasPrefix("sk-") ? bundledKey : "")
        if isDemo { seedDemo() }
    }

    // MARK: Derived

    var plan: Plan { Plan.make(for: profile, focusSleep: focusSleep) }

    var todayMeals: [Meal] {
        meals.filter { Calendar.current.isDateInToday($0.date) }.sorted { $0.date < $1.date }
    }
    var caloriesToday: Int { todayMeals.reduce(0) { $0 + $1.calories } }
    var proteinToday: Int { todayMeals.reduce(0) { $0 + $1.protein } }
    var carbsToday: Int { todayMeals.reduce(0) { $0 + $1.carbs } }
    var fatToday: Int { todayMeals.reduce(0) { $0 + $1.fat } }
    var stepsToday: Int { Int(stepsHistory.last.map { Calendar.current.isDateInToday($0.date) ? $0.value : 0 } ?? 0) }
    var lastNightSleep: Double { sleepHistory.last.map { Calendar.current.isDateInToday($0.date) ? $0.value : 0 } ?? 0 }

    var suggestions: [Suggestion] {
        Coach.suggestions(.init(profile: profile, plan: plan, focusSleep: focusSleep,
                                caloriesToday: caloriesToday, proteinToday: proteinToday,
                                loggedTypes: Set(todayMeals.map(\.type)),
                                steps: stepsToday, lastNightSleep: lastNightSleep))
    }

    func caloriesHistory(days: Int) -> [DayStat] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let total = meals.filter { cal.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.calories }
            return DayStat(date: day, value: Double(total))
        }
    }

    // MARK: Actions

    func addMeal(_ meal: Meal) {
        meals.append(meal)
        if healthConnected && !isDemo {
            Task { await health.saveMeal(calories: meal.calories, date: meal.date) }
        }
        updateWidget()
    }

    func deleteMeal(_ meal: Meal) {
        meals.removeAll { $0.id == meal.id }
        updateWidget()
    }

    func connectHealth() async {
        healthConnected = await health.requestAuthorization()
        await refreshHealth()
    }

    func enableNotifications() async {
        notificationsOn = await NotificationManager.requestAuthorization()
    }

    func refreshHealth() async {
        if !isDemo, healthConnected {
            async let steps = health.dailySteps(days: 30)
            async let sleep = health.dailySleep(days: 30)
            stepsHistory = await steps
            sleepHistory = await sleep
        }
        updateWidget()
    }

    func refreshNudges() {
        guard hasOnboarded else { return }
        NotificationManager.reschedule(profile: profile, plan: plan, focusSleep: focusSleep, enabled: notificationsOn)
        updateWidget()
    }

    func completeOnboarding() {
        hasOnboarded = true
        refreshNudges()
    }

    func resetAll() {
        meals = []
        focusSleep = false
        profile = UserProfile()
        hasOnboarded = false
    }

    func updateWidget() {
        let next = suggestions.first
        WidgetSnapshot(calories: caloriesToday, calorieGoal: plan.calories,
                       steps: stepsToday, stepGoal: plan.steps,
                       sleepHours: lastNightSleep, sleepGoal: plan.sleepHours,
                       nextTitle: next?.title ?? "", nextDetail: next?.detail ?? "",
                       focusSleep: focusSleep, updatedAt: .now).save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Persistence

    private func persist() {
        let enc = JSONEncoder()
        defaults.set(try? enc.encode(profile), forKey: "profile")
        defaults.set(try? enc.encode(meals), forKey: "meals")
        defaults.set(hasOnboarded, forKey: "hasOnboarded")
        defaults.set(focusSleep, forKey: "focusSleep")
        defaults.set(notificationsOn, forKey: "notificationsOn")
        defaults.set(healthConnected, forKey: "healthConnected")
        defaults.set(openAIKey, forKey: "openAIKey")
    }

    // MARK: Demo data (launch with -demo)

    private func seedDemo() {
        hasOnboarded = true
        healthConnected = true
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var rng = SeededGenerator(seed: 42)
        var demoMeals: [Meal] = []
        for offset in (1..<30).reversed() {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            for (type, minutes) in [(MealType.breakfast, profile.breakfastMinutes), (.lunch, profile.lunchMinutes), (.dinner, profile.dinnerMinutes)] {
                let kcal = Int(Double(plan.calories) * type.share * Double.random(in: 0.8...1.25, using: &rng))
                demoMeals.append(Meal(date: day.addingTimeInterval(Double(minutes * 60)), type: type, title: type.title, transcript: "",
                                      items: [FoodItem(name: type.title, calories: kcal, protein: kcal / 20, carbs: kcal / 9, fat: kcal / 30)],
                                      healthScore: 7))
            }
        }
        let now = Date.now.minutesSinceMidnight
        if now > profile.breakfastMinutes {
            demoMeals.append(Meal(date: .todayAt(minutes: profile.breakfastMinutes), type: .breakfast, title: "Greek yogurt with berries",
                                  transcript: "Greek yogurt with berries and a coffee with milk",
                                  items: [FoodItem(name: "Greek yogurt", calories: 130, protein: 15, carbs: 8, fat: 4),
                                          FoodItem(name: "Berries", calories: 60, protein: 1, carbs: 14, fat: 0),
                                          FoodItem(name: "Coffee with milk", calories: 120, protein: 6, carbs: 10, fat: 5)],
                                  healthScore: 9))
        }
        if now > profile.lunchMinutes + 30 {
            demoMeals.append(Meal(date: .todayAt(minutes: profile.lunchMinutes), type: .lunch, title: "Chicken, rice and salad",
                                  transcript: "Chicken with rice and a salad",
                                  items: [FoodItem(name: "Chicken breast", calories: 250, protein: 45, carbs: 0, fat: 6),
                                          FoodItem(name: "Rice", calories: 240, protein: 5, carbs: 53, fat: 1),
                                          FoodItem(name: "Salad", calories: 150, protein: 4, carbs: 12, fat: 10)],
                                  healthScore: 8))
        }
        meals = demoMeals

        let dayFraction = min(max(Double(now - profile.wakeMinutes) / Double(16 * 60), 0.05), 1)
        stepsHistory = (0..<30).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let full = Double.random(in: 4500...11500, using: &rng)
            return DayStat(date: day, value: offset == 0 ? (full * dayFraction * 0.7).rounded() : full.rounded())
        }
        sleepHistory = (0..<30).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayStat(date: day, value: offset == 0 ? 6.3 : Double.random(in: 5.8...8.4, using: &rng))
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
