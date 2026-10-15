import BackgroundTasks
import Foundation
import Observation
import WidgetKit

@MainActor
@Observable
final class AppState {
    static let shared = AppState()
    nonisolated static let refreshTaskID = "com.lucaspons.vita.refresh"

    var profile: UserProfile { didSet { persist() } }
    var hasOnboarded: Bool { didSet { persist() } }
    var focusSleep: Bool { didSet { persist(); refreshNudges() } }
    var notificationsOn: Bool { didSet { persist(); refreshNudges() } }
    var healthConnected: Bool { didSet { persist() } }
    /// User's own OpenAI key, kept in the Keychain.
    var openAIKey: String { didSet { Keychain.set("openAIKey", openAIKey) } }
    /// Free hosted AI logs left, as last reported by the server.
    var freeAILogsLeft: Int? { didSet { persist() } }
    var paywallShownDay: String { didSet { persist() } }
    let pro = ProStore()
    var meals: [Meal] { didSet { persist() } }
    /// "yyyy-MM-dd|mealType" for meals the user chose to skip from a notification.
    var skippedMeals: [String] { didSet { persist() } }
    var sleepLogs: [SleepLog] { didSet { persist() } }
    /// Day key of the last morning we asked "How long did you sleep?".
    var sleepPromptedDay: String { didSet { persist() } }
    /// Workouts logged in Vita (Health ones are read fresh into `healthWorkouts`).
    var workoutLogs: [Workout] { didSet { persist() } }
    /// Bumped whenever the user logs a meal, workout or sleep; drives the success haptic.
    private(set) var entriesLogged = 0
    /// Start of workout tracking, so "no workout in 3 days" doesn't fire for brand-new users.
    var activitySince: Date { didSet { persist() } }
    private var healthWorkoutsAsked: Bool { didSet { persist() } }
    var pendingWorkoutLog = false

    /// Set when a notification asks to open the voice log.
    var pendingVoiceLog: VoiceLogRequest?
    private var nudgeTask: Task<Void, Never>?

    var stepsHistory: [DayStat] = []
    /// Nightly sleep as measured by Apple Health (0 when nothing was recorded).
    var healthSleep: [DayStat] = []
    var healthWorkouts: [Workout] = []

    let health = HealthManager()
    let isDemo: Bool

    private let defaults = AppGroup.defaults

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-reset") {
            for key in ["profile", "hasOnboarded", "focusSleep", "notificationsOn", "healthConnected", "openAIKey", "meals", "skippedMeals", "freeAILogsLeft", "paywallShownDay", "sleepLogs", "sleepPromptedDay", "workoutLogs", "activitySince", "healthWorkoutsAsked"] {
                AppGroup.defaults.removeObject(forKey: key)
            }
        }
        isDemo = args.contains("-demo")
        let d = AppGroup.defaults
        profile = d.data(forKey: "profile").flatMap { try? JSONDecoder().decode(UserProfile.self, from: $0) } ?? UserProfile()
        meals = d.data(forKey: "meals").flatMap { try? JSONDecoder().decode([Meal].self, from: $0) } ?? []
        skippedMeals = d.stringArray(forKey: "skippedMeals") ?? []
        sleepLogs = d.data(forKey: "sleepLogs").flatMap { try? JSONDecoder().decode([SleepLog].self, from: $0) } ?? []
        sleepPromptedDay = d.string(forKey: "sleepPromptedDay") ?? ""
        workoutLogs = d.data(forKey: "workoutLogs").flatMap { try? JSONDecoder().decode([Workout].self, from: $0) } ?? []
        if d.object(forKey: "activitySince") == nil { d.set(Date.now, forKey: "activitySince") }
        activitySince = d.object(forKey: "activitySince") as? Date ?? .now
        healthWorkoutsAsked = d.bool(forKey: "healthWorkoutsAsked")
        hasOnboarded = d.bool(forKey: "hasOnboarded")
        focusSleep = d.bool(forKey: "focusSleep")
        notificationsOn = d.bool(forKey: "notificationsOn")
        healthConnected = d.bool(forKey: "healthConnected")
        if args.contains("-reset") { Keychain.set("openAIKey", nil) }
        if let legacy = d.string(forKey: "openAIKey") {
            Keychain.set("openAIKey", legacy)
            d.removeObject(forKey: "openAIKey")
        }
        openAIKey = Keychain.get("openAIKey") ?? ""
        freeAILogsLeft = d.object(forKey: "freeAILogsLeft") as? Int
        paywallShownDay = d.string(forKey: "paywallShownDay") ?? ""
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

    /// How far back Health is read: enough for six months of month-over-month Stats.
    static let historyDays = 190

    /// Nightly sleep over `historyDays`: what you entered by hand, otherwise what Health measured.
    var sleepHistory: [DayStat] {
        let manual = Dictionary(sleepLogs.map { ($0.day, $0.hours) }, uniquingKeysWith: { $1 })
        let cal = Calendar.current
        let measured = Dictionary(healthSleep.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        let today = cal.startOfDay(for: .now)
        return (0..<Self.historyDays).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayStat(date: day, value: manual[Self.dayKey(day)] ?? measured[day] ?? 0)
        }
    }

    var lastNightSleep: Double { sleepHours(for: .now) }

    var doneMealsToday: Set<MealType> {
        let today = Self.dayKey(.now)
        let skipped = skippedMeals.compactMap { key -> MealType? in
            let parts = key.split(separator: "|")
            return parts.count == 2 && parts[0] == today ? MealType(rawValue: String(parts[1])) : nil
        }
        return Set(todayMeals.map(\.type)).union(skipped)
    }

    /// Typical meal times from the last 14 days of logs (median, rounded to 5 min).
    var learnedMealMinutes: [MealType: Int] {
        let cal = Calendar.current
        guard let since = cal.date(byAdding: .day, value: -14, to: .now) else { return [:] }
        var out: [MealType: Int] = [:]
        for type in [MealType.breakfast, .lunch, .dinner] {
            let times = meals
                .filter { $0.type == type && $0.date >= since && !cal.isDateInToday($0.date) }
                .map(\.date.minutesSinceMidnight)
                .sorted()
            guard times.count >= 4 else { continue }
            out[type] = (times[times.count / 2] + 2) / 5 * 5
        }
        return out
    }

    /// The profile with meal times moved to when the user actually eats, if that differs by 20+ min.
    var effectiveProfile: UserProfile {
        var p = profile
        let learned = learnedMealMinutes
        let paths: [(MealType, WritableKeyPath<UserProfile, Int>)] = [
            (.breakfast, \.breakfastMinutes), (.lunch, \.lunchMinutes), (.dinner, \.dinnerMinutes),
        ]
        for (type, path) in paths {
            if let m = learned[type], abs(m - p[keyPath: path]) >= 20 { p[keyPath: path] = m }
        }
        return p
    }

    var learnedScheduleNote: String? {
        let p = profile, e = effectiveProfile
        let changes = [(MealType.breakfast, p.breakfastMinutes, e.breakfastMinutes),
                       (.lunch, p.lunchMinutes, e.lunchMinutes),
                       (.dinner, p.dinnerMinutes, e.dinnerMinutes)]
            .filter { $0.1 != $0.2 }
            .map { "\($0.0.title.lowercased()) ~\($0.2.clockString)" }
        guard !changes.isEmpty else { return nil }
        return "Reminders follow when you actually eat: \(changes.joined(separator: ", "))."
    }

    // MARK: Vita Score

    /// 0 at wake-up, 1 at bedtime.
    var dayProgress: Double {
        let wake = profile.wakeMinutes
        var bed = profile.bedMinutes
        if bed <= wake { bed += 24 * 60 }
        return min(max(Double(Date.now.minutesSinceMidnight - wake) / Double(bed - wake), 0), 1)
    }

    func score(for day: Date, progress: Double) -> VitaScore {
        let cal = Calendar.current
        let dayMeals = meals.filter { cal.isDate($0.date, inSameDayAs: day) }
        let sleep = sleepHours(for: day)
        let steps = stepsHistory.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        return score(meals: dayMeals, sleep: sleep, steps: Int(steps), workoutMinutes: workoutMinutes(on: day), progress: progress)
    }

    private func score(meals dayMeals: [Meal], sleep: Double, steps: Int, workoutMinutes: Int, progress: Double) -> VitaScore {
        let p = plan
        return VitaScore.make(.init(
            sleepHours: sleep, sleepGoal: p.sleepHours,
            steps: steps, stepGoal: p.steps,
            calories: dayMeals.reduce(0) { $0 + $1.calories }, calorieGoal: p.calories,
            protein: dayMeals.reduce(0) { $0 + $1.protein }, proteinGoal: p.protein,
            mealHealth: dayMeals.isEmpty ? nil : Double(dayMeals.reduce(0) { $0 + $1.healthScore }) / Double(dayMeals.count),
            dayProgress: progress, focusSleep: focusSleep,
            workoutMinutes: workoutMinutes, workoutTarget: dailyWorkoutTarget))
    }

    // MARK: Stats

    var insightGoals: InsightGoals {
        let p = plan
        return InsightGoals(sleepHours: p.sleepHours, steps: p.steps, calories: p.calories,
                            weeklyWorkoutMinutes: p.weeklyActiveMinutes)
    }

    /// One summary per day from the first recorded data (at most `historyDays` back) to today, oldest first.
    func daySummaries() -> [DaySummary] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let sleep = Dictionary(sleepHistory.filter { $0.value > 0 }.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        let steps = Dictionary(stepsHistory.filter { $0.value > 0 }.map { (cal.startOfDay(for: $0.date), Int($0.value)) }, uniquingKeysWith: { $1 })
        let mealsByDay = Dictionary(grouping: meals) { cal.startOfDay(for: $0.date) }
        let minutesByDay = Dictionary(grouping: workouts) { cal.startOfDay(for: $0.date) }.mapValues { $0.reduce(0) { $0 + $1.minutes } }
        let firstData = (Array(sleep.keys) + Array(steps.keys) + Array(mealsByDay.keys) + Array(minutesByDay.keys)).min() ?? today
        let start = max(firstData, cal.date(byAdding: .day, value: -(Self.historyDays - 1), to: today) ?? firstData)
        let progress = dayProgress

        var out: [DaySummary] = []
        var day = start
        while day <= today {
            let dayMeals = mealsByDay[day] ?? []
            let s = sleep[day] ?? 0, st = steps[day] ?? 0, w = minutesByDay[day] ?? 0
            let hasData = !dayMeals.isEmpty || s > 0 || st > 0 || w > 0
            let score = hasData ? score(meals: dayMeals, sleep: s, steps: st, workoutMinutes: w, progress: day == today ? progress : 1) : nil
            out.append(DaySummary(date: day, score: score, sleepHours: s, steps: st, workoutMinutes: w,
                                  calories: dayMeals.reduce(0) { $0 + $1.calories },
                                  protein: dayMeals.reduce(0) { $0 + $1.protein }, mealCount: dayMeals.count))
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return out
    }

    var todayScore: VitaScore { score(for: .now, progress: dayProgress) }

    func scoreHistory(days: Int) -> [DayStat] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let s = offset == 0 ? todayScore : score(for: day, progress: 1)
            return DayStat(date: day, value: Double(s.total))
        }
    }

    /// Today's score compared with the average of the previous 7 days.
    var weekDelta: Int? {
        let past = scoreHistory(days: 8).dropLast().map(\.value).filter { $0 > 0 }
        guard past.count >= 3 else { return nil }
        return todayScore.total - Int((past.reduce(0, +) / Double(past.count)).rounded())
    }

    var suggestions: [Suggestion] {
        Coach.suggestions(.init(profile: effectiveProfile, plan: plan, focusSleep: focusSleep,
                                caloriesToday: caloriesToday, proteinToday: proteinToday,
                                loggedTypes: doneMealsToday,
                                steps: stepsToday, lastNightSleep: lastNightSleep,
                                daysWithoutWorkout: daysWithoutWorkout, workedOutToday: workoutMinutes(on: .now) > 0))
    }

    // MARK: Week

    /// The seven days of this week, starting on the user's first weekday.
    var weekDays: [Date] {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: .weekOfYear, for: .now)?.start else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    /// A day's Vita Score (today so far); nil for days that haven't happened yet.
    func dayScore(_ day: Date) -> VitaScore? {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return todayScore }
        return cal.startOfDay(for: day) < cal.startOfDay(for: .now) ? score(for: day, progress: 1) : nil
    }

    /// This week so far: each part and the total averaged over the days that have a score.
    var weekScore: VitaScore? { Self.average(weekDays.compactMap(dayScore)) }

    /// Last week's average Vita Score, once at least 3 of its days have one.
    var lastWeekScore: Int? {
        let cal = Calendar.current
        let scores = weekDays.compactMap { cal.date(byAdding: .day, value: -7, to: $0) }
            .map { score(for: $0, progress: 1) }
            .filter { $0.total > 0 }
        guard scores.count >= 3 else { return nil }
        return Self.average(scores)?.total
    }

    var weekScoreDelta: Int? {
        guard let now = weekScore?.total, let before = lastWeekScore else { return nil }
        return now - before
    }

    /// Days this week (today included) where calories landed within 10% of the target.
    var daysOnCalorieTarget: Int {
        let cal = Calendar.current
        let goal = Double(max(plan.calories, 1))
        return weekDays.filter { day in
            guard cal.startOfDay(for: day) <= cal.startOfDay(for: .now) else { return false }
            let kcal = meals.filter { cal.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.calories }
            return kcal > 0 && abs(Double(kcal) / goal - 1) <= 0.1
        }.count
    }

    /// Average of this week's known nights (the night before each morning, last night included).
    var weekSleepAverage: Double? {
        let cal = Calendar.current
        let nights = sleepHistory.filter { night in night.value > 0 && weekDays.contains { cal.isDate($0, inSameDayAs: night.date) } }
        guard !nights.isEmpty else { return nil }
        return nights.reduce(0) { $0 + $1.value } / Double(nights.count)
    }

    private static func average(_ scores: [VitaScore]) -> VitaScore? {
        let scored = scores.filter { $0.total > 0 }
        guard !scored.isEmpty else { return nil }
        func mean(_ values: [Int]) -> Int? {
            values.isEmpty ? nil : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
        }
        return VitaScore(sleep: mean(scored.compactMap(\.sleep)), activity: mean(scored.compactMap(\.activity)),
                         food: mean(scored.compactMap(\.food)), total: mean(scored.map(\.total)) ?? 0)
    }

    // MARK: Actions

    func addMeal(_ meal: Meal) {
        meals.append(meal)
        entriesLogged += 1
        if healthConnected && !isDemo {
            Task { await health.saveMeal(calories: meal.calories, date: meal.date) }
        }
        refreshNudges()
    }

    /// Now for today; for a past day, that day's usual time for the meal.
    func mealDate(_ type: MealType, on day: Date) -> Date {
        if Calendar.current.isDateInToday(day) { return .now }
        let minutes = switch type {
        case .breakfast: profile.breakfastMinutes
        case .lunch: profile.lunchMinutes
        case .dinner: profile.dinnerMinutes
        case .snack: 16 * 60 + 30
        }
        return day.at(minutes: minutes)
    }

    func meals(on day: Date) -> [Meal] {
        meals.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }

    func workouts(on day: Date) -> [Workout] {
        workouts.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
    }

    func deleteMeal(_ meal: Meal) {
        meals.removeAll { $0.id == meal.id }
        refreshNudges()
    }

    func connectHealth() async {
        healthConnected = await health.requestAuthorization()
        startBackgroundUpdates()
        await refreshHealth()
    }

    func enableNotifications() async {
        notificationsOn = await NotificationManager.requestAuthorization()
    }

    func refreshHealth() async {
        if !isDemo, healthConnected {
            async let steps = health.dailySteps(days: Self.historyDays)
            async let sleep = health.dailySleep(days: Self.historyDays)
            async let workouts = health.workouts(days: Self.historyDays)
            stepsHistory = await steps
            healthSleep = await sleep
            healthWorkouts = await workouts
        }
        updateWidget()
    }

    func refreshNudges() {
        guard hasOnboarded else { return }
        let input = NudgeInput(profile: effectiveProfile, plan: plan, focusSleep: focusSleep, enabled: notificationsOn,
                               caloriesToday: caloriesToday, doneMealsToday: doneMealsToday,
                               stepsToday: stepsToday, hasStepData: healthConnected,
                               lastNightSleep: lastNightSleep, daysWithoutWorkout: daysWithoutWorkout)
        // Chain so overlapping re-plans never interleave their remove/add calls.
        let previous = nudgeTask
        nudgeTask = Task {
            await previous?.value
            await NotificationManager.reschedule(input)
        }
        updateWidget()
    }

    // MARK: Background

    /// Health wakes the app when new steps or sleep arrive; we re-plan reminders and refresh the widget.
    func startBackgroundUpdates() {
        guard healthConnected, !isDemo else { return }
        health.observeChanges {
            await AppState.shared.backgroundRefresh()
        }
    }

    func backgroundRefresh() async {
        await refreshHealth()
        refreshNudges()
        await nudgeTask?.value
        Self.scheduleBackgroundRefresh()
    }

    nonisolated static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = .now.addingTimeInterval(45 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Notification actions

    func skip(_ type: MealType) {
        let today = Self.dayKey(.now)
        skippedMeals = skippedMeals.filter { $0.hasPrefix(today) } + ["\(today)|\(type.rawValue)"]
        refreshNudges()
    }

    func openVoiceLog(_ type: MealType?) {
        pendingVoiceLog = VoiceLogRequest(meal: type)
    }

    func openWorkoutLog() {
        pendingWorkoutLog = true
    }

    // MARK: Workouts

    var workouts: [Workout] { (workoutLogs + healthWorkouts).sorted { $0.date < $1.date } }

    var weekWorkouts: [Workout] {
        guard let week = Calendar.current.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return workouts.filter { week.contains($0.date) }
    }

    var weekActiveMinutes: Int { weekWorkouts.reduce(0) { $0 + $1.minutes } }

    /// Minutes that make a full workout day: the weekly goal over 5 days.
    var dailyWorkoutTarget: Int { max(plan.weeklyActiveMinutes / 5, 10) }

    func workoutMinutes(on day: Date) -> Int {
        workouts.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.minutes }
    }

    /// Whole days since the last workout (or since tracking started).
    var daysWithoutWorkout: Int {
        let cal = Calendar.current
        let last = max(workouts.last?.date ?? .distantPast, activitySince)
        return cal.dateComponents([.day], from: cal.startOfDay(for: last), to: cal.startOfDay(for: .now)).day ?? 0
    }

    /// Today's workouts end now; past days get an early-evening start.
    func addWorkout(_ kind: WorkoutKind, minutes: Int, on day: Date = .now) {
        let kcal = Int((kind.met * profile.weightKg * Double(minutes) / 60).rounded())
        let start = Calendar.current.isDateInToday(day)
            ? Date.now.addingTimeInterval(-Double(minutes * 60))
            : day.at(minutes: 18 * 60)
        workoutLogs = Array(workoutLogs.suffix(500)) + [Workout(date: start, kind: kind, minutes: minutes, calories: kcal)]
        entriesLogged += 1
        refreshNudges()
    }

    func deleteWorkout(_ workout: Workout) {
        workoutLogs.removeAll { $0.id == workout.id }
        refreshNudges()
    }

    /// Users who connected Health before workouts existed get asked once for the new permission.
    func askForWorkoutAccessIfNeeded() async {
        guard healthConnected, !isDemo, !healthWorkoutsAsked else { return }
        healthWorkoutsAsked = true
        _ = await health.requestAuthorization()
    }

    // MARK: Sleep check-in

    /// Ask once per morning, only when nothing is known about last night.
    var needsSleepCheckIn: Bool {
        let now = Date.now.minutesSinceMidnight
        return hasOnboarded && lastNightSleep == 0 && sleepPromptedDay != Self.dayKey(.now)
            && now >= max(profile.wakeMinutes - 120, 0) && now < 20 * 60
    }

    var todaySleepLog: SleepLog? { sleepLog(for: .now) }

    /// What was entered by hand for the night ending on the morning of `day`.
    func sleepLog(for day: Date) -> SleepLog? { sleepLogs.first { $0.day == Self.dayKey(day) } }

    /// Sleep for the night ending on the morning of `day` (0 when unknown).
    func sleepHours(for day: Date) -> Double {
        if let log = sleepLog(for: day) { return log.hours }
        return healthSleep.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0
    }

    /// Last night's sleep if known, else the usual bed → wake time.
    var suggestedSleepHours: Double { suggestedSleepHours(for: .now) }

    func suggestedSleepHours(for day: Date) -> Double {
        let known = sleepHours(for: day)
        if known > 0 { return (known * 4).rounded() / 4 }
        let minutes = (profile.wakeMinutes - profile.bedMinutes + 24 * 60) % (24 * 60)
        return minutes == 0 ? plan.sleepHours : (Double(minutes) / 15).rounded() / 4
    }

    /// `day` is the morning you woke up.
    func logSleep(hours: Double, quality: SleepQuality?, for day: Date = .now) {
        let key = Self.dayKey(day)
        sleepLogs = Array(sleepLogs.filter { $0.day != key }.suffix(Self.historyDays)) + [SleepLog(day: key, hours: hours, quality: quality)]
        if Calendar.current.isDateInToday(day) { sleepPromptedDay = key }
        entriesLogged += 1
        refreshNudges()
    }

    func markSleepPrompted() {
        sleepPromptedDay = Self.dayKey(.now)
    }

    private static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: Food AI

    var usesOwnKey: Bool { !openAIKey.isEmpty }

    /// Analyzes a meal and returns whether to offer Vita Pro (free allowance just ran out, at most once a day).
    func analyzeFood(_ text: String) async -> ([FoodAnalysis], offerPro: Bool) {
        let r = await FoodAnalyzer.analyze(text, apiKey: openAIKey, transaction: pro.activeTransaction)
        if r.source == .vita || r.limitReached { freeAILogsLeft = r.isPro ? freeAILogsLeft : r.freeRemaining }
        let today = Self.dayKey(.now)
        let offer = r.limitReached && paywallShownDay != today
        if offer { paywallShownDay = today }
        return (r.meals, offer)
    }

    func refreshAIStatus() async {
        await pro.load()
        guard !usesOwnKey, let s = await VitaAPI.status(transaction: pro.activeTransaction) else { return }
        freeAILogsLeft = s.freeRemaining
    }

    func completeOnboarding() {
        hasOnboarded = true
        refreshNudges()
    }

    func resetAll() {
        meals = []
        skippedMeals = []
        sleepLogs = []
        sleepPromptedDay = ""
        workoutLogs = []
        activitySince = .now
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
                       focusSleep: focusSleep, score: todayScore, weekDelta: weekDelta,
                       updatedAt: .now).save()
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
        defaults.set(freeAILogsLeft, forKey: "freeAILogsLeft")
        defaults.set(paywallShownDay, forKey: "paywallShownDay")
        defaults.set(skippedMeals, forKey: "skippedMeals")
        defaults.set(try? enc.encode(sleepLogs), forKey: "sleepLogs")
        defaults.set(sleepPromptedDay, forKey: "sleepPromptedDay")
        defaults.set(try? enc.encode(workoutLogs), forKey: "workoutLogs")
        defaults.set(activitySince, forKey: "activitySince")
        defaults.set(healthWorkoutsAsked, forKey: "healthWorkoutsAsked")
    }

    // MARK: Demo data (launch with -demo)

    private static let demoDishes: [MealType: [String]] = [
        .breakfast: ["Oatmeal with banana", "Greek yogurt with berries", "Eggs on toast"],
        .lunch: ["Chicken, rice and salad", "Pasta with tuna", "Poke bowl", "Lentil soup"],
        .dinner: ["Salmon with potatoes", "Veggie omelette", "Steak and vegetables", "Chicken curry"],
    ]

    private static let demoRoughDays: Set<Int> = [4, 11, 18, 23]

    private func seedDemo() {
        hasOnboarded = true
        sleepLogs = []
        healthConnected = true
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var rng = SeededGenerator(seed: 42)
        var demoMeals: [Meal] = []
        for offset in (1..<30).reversed() {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            for (type, minutes) in [(MealType.breakfast, profile.breakfastMinutes), (.lunch, profile.lunchMinutes), (.dinner, profile.dinnerMinutes)] {
                let overate = offset == 11 && type == .dinner ? 2.2 : 1
                let kcal = Int(Double(plan.calories) * type.share * overate * Double.random(in: 0.8...1.25, using: &rng))
                let options = Self.demoDishes[type] ?? [type.title]
                let name = options[Int.random(in: 0..<options.count, using: &rng)]
                demoMeals.append(Meal(date: day.addingTimeInterval(Double(minutes * 60)), type: type, title: name, transcript: "",
                                      items: [FoodItem(name: name, calories: kcal, protein: kcal / 19, carbs: kcal / 9, fat: kcal / 30)],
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
        // Today runs behind on steps so the move nudge can be seen in the afternoon.
        stepsHistory = (0..<30).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            // A few rough days so the calendar and best/worst insights have something to show.
            let full = Self.demoRoughDays.contains(offset) ? Double.random(in: 1800...3200, using: &rng) : Double.random(in: 4500...11500, using: &rng)
            return DayStat(date: day, value: offset == 0 ? (full * dayFraction * 0.3).rounded() : full.rounded())
        }
        healthSleep = (0..<30).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let hours = Self.demoRoughDays.contains(offset) ? Double.random(in: 4.6...5.4, using: &rng) : Double.random(in: 5.8...8.4, using: &rng)
            return DayStat(date: day, value: offset == 0 ? 6.3 : hours)
        }
        // Last workout 3 days ago, so the "no workout in 3 days" nudge shows.
        workoutLogs = []
        activitySince = cal.date(byAdding: .day, value: -(Self.historyDays - 1), to: today) ?? today
        let kinds: [WorkoutKind] = [.gym, .run, .racket, .cycling, .walk]
        healthWorkouts = [28, 26, 24, 21, 19, 17, 14, 12, 10, 7, 5, 3].enumerated().compactMap { n, offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let minutes = [30, 45, 60][n % 3]
            let kind = kinds[n % kinds.count]
            return Workout(date: day.addingTimeInterval(18.5 * 3600), kind: kind, minutes: minutes,
                           calories: Int(kind.met * profile.weightKg * Double(minutes) / 60), fromHealth: true)
        }
        seedOlderDemoHistory(today: today)
        // `-demo -stepsOnly`: a phone that only has steps, nothing logged.
        if ProcessInfo.processInfo.arguments.contains("-stepsOnly") {
            meals = []
            sleepLogs = []
            workoutLogs = []
            healthSleep = []
            healthWorkouts = []
        }
    }

    /// Months before the last 30 days, a little worse the further back, so Stats shows month-over-month progress.
    /// Uses its own generator so the last 30 days (and Home) look the same as before.
    private func seedOlderDemoHistory(today: Date) {
        let cal = Calendar.current
        var rng = SeededGenerator(seed: 7)
        let kinds: [WorkoutKind] = [.gym, .run, .racket, .cycling, .walk]
        var steps: [DayStat] = [], sleep: [DayStat] = [], olderMeals: [Meal] = [], workouts: [Workout] = []
        for offset in (30..<Self.historyDays).reversed() {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            // 0 just before the last 30 days, 1 six months back.
            let past = Double(offset - 30) / Double(Self.historyDays - 30)
            let rough = offset % 9 == 0
            steps.append(DayStat(date: day, value: (Double.random(in: rough ? 1800...3500 : 4200...10800, using: &rng) * (0.85 - 0.3 * past)).rounded()))
            sleep.append(DayStat(date: day, value: Double.random(in: rough ? 4.6...5.6 : 5.7...8.1, using: &rng) - 0.35 - 0.6 * past))
            if Double.random(in: 0...1, using: &rng) < 0.2 + 0.3 * past { continue }
            let drift = 1 + Double.random(in: -0.15...0.22, using: &rng) * (1.3 + 1.8 * past)
            for (type, minutes) in [(MealType.breakfast, profile.breakfastMinutes), (.lunch, profile.lunchMinutes), (.dinner, profile.dinnerMinutes)] {
                let kcal = Int(Double(plan.calories) * type.share * drift * Double.random(in: 0.95...1.05, using: &rng))
                let options = Self.demoDishes[type] ?? [type.title]
                let name = options[Int.random(in: 0..<options.count, using: &rng)]
                olderMeals.append(Meal(date: day.addingTimeInterval(Double(minutes * 60)), type: type, title: name, transcript: "",
                                       items: [FoodItem(name: name, calories: kcal, protein: kcal / 19, carbs: kcal / 9, fat: kcal / 30)],
                                       healthScore: 7))
            }
            if Double.random(in: 0...1, using: &rng) < 0.3 - 0.2 * past {
                let minutes = [30, 45, 60][Int.random(in: 0..<3, using: &rng)]
                let kind = kinds[Int.random(in: 0..<kinds.count, using: &rng)]
                workouts.append(Workout(date: day.addingTimeInterval(18.5 * 3600), kind: kind, minutes: minutes,
                                        calories: Int(kind.met * profile.weightKg * Double(minutes) / 60), fromHealth: true))
            }
        }
        meals = olderMeals + meals
        stepsHistory = steps + stepsHistory
        healthSleep = sleep + healthSleep
        healthWorkouts = workouts + healthWorkouts
    }
}

struct VoiceLogRequest: Equatable {
    let id = UUID()
    var meal: MealType?
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
