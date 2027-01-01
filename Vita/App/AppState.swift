import BackgroundTasks
import Foundation
import Observation
import SwiftUI
import WidgetKit

@MainActor
@Observable
final class AppState {
    static let shared = AppState()
    nonisolated static let refreshTaskID = "com.lucaspons.vita.refresh"

    var profile: UserProfile {
        didSet {
            if profile.weightKg != oldValue.weightKg { weighedAt = .now }
            persist()
            if profile.sleepGoal != oldValue.sleepGoal || profile.birthDate != oldValue.birthDate { updateNightScores() }
        }
    }
    var hasOnboarded: Bool { didSet { persist() } }
    var focusSleep: Bool { didSet { persist(); updateNightScores(); refreshNudges() } }
    var healthConnected: Bool { didSet { persist() } }
    /// The notifications set up in You → Notifications.
    var reminders: [Reminder] { didSet { persist(); refreshNudges() } }
    /// When the weight was last entered, for the weigh-in reminder.
    private(set) var weighedAt: Date? { didSet { AppGroup.defaults.set(weighedAt, forKey: "weighedAt") } }
    var paywallShownDay: String { didSet { persist() } }
    let pro = ProStore()
    /// Meals the user actually logged.
    var loggedMeals: [Meal] { didSet { persist() } }
    var meals: [Meal] { loggedMeals }
    /// Only written by onboarding's "What do you usually eat?" step; nothing in the app shows them.
    var dishes: [Dish] { didSet { SharedStore.dishes = dishes } }
    /// "yyyy-MM-dd|mealType" for meals the user chose to skip from a notification.
    var skippedMeals: [String] { didSet { persist() } }
    var sleepLogs: [SleepLog] { didSet { persist() } }
    /// Day key of the last morning we asked "How long did you sleep?".
    var sleepPromptedDay: String { didSet { persist() } }
    /// Workouts logged in Vita (Health ones are read fresh into `healthWorkouts`).
    var workoutLogs: [Workout] { didSet { persist() } }
    /// Up to two usual activities ("Run 7 km", "Gym 30 min"), logged in one tap from the Quick log widget.
    var activityPresets: [ActivityPreset] {
        didSet { SharedStore.activityPresets = activityPresets; updateWidget() }
    }
    /// Bumped whenever the user logs a meal, workout or sleep; drives the success haptic.
    private(set) var entriesLogged = 0
    /// Start of workout tracking, so "no workout in 3 days" doesn't fire for brand-new users.
    var activitySince: Date { didSet { persist() } }
    var pendingWorkoutLog = false
    /// Set when the Quick log widget asks to add a usual activity; You opens the editor.
    var pendingAddActivity = false

    /// Set when a notification asks to open the voice log.
    var pendingVoiceLog: VoiceLogRequest?
    /// Set when a reminder is tapped.
    var pendingReminder: ReminderType?
    private var nudgeTask: Task<Void, Never>?

    /// Daily walking + running distance from Apple Health, in meters. Read `walkHistory` instead.
    private var healthDistance: [DayStat] = []
    /// Daily steps from Apple Health. Read `stepHistory` instead.
    private var healthSteps: [DayStat] = []
    /// Nightly sleep as measured by Apple Health (0 when nothing was recorded).
    var healthSleep: [DayStat] = []
    /// Meters walked last week from Monday up to this same weekday and time (Apple Health), for the week comparison.
    var walkLastWeekByNow: Double?
    var healthWorkouts: [Workout] = []
    /// Meters walked in each hour, per day looked at on Home (keyed by start of day).
    private(set) var hourlyWalk: [Date: [DayStat]] = [:]
    /// Steps in each hour, per day asked for with `loadHourlySteps` (keyed by start of day).
    private(set) var hourlySteps: [Date: [DayStat]] = [:]
    /// Where the band stands, for Home's band button.
    private(set) var bandState = BandState.notPaired
    /// As last read; nil before the first read that reports it.
    private(set) var bandBattery: BandBattery?
    private var nightScores: [Date: NightScores] = [:]
    /// Heart rate and nights from the band (sample ones in the demo).
    private(set) var band = BandData()
    private var bandHistory = BandHistory()
    private(set) var isSyncingBand = false
    /// When the band was last read successfully.
    var bandLastSync: Date? { bandHistory.lastSync }
    /// Goes up after each successful sync, for the "Updated" message.
    private(set) var bandUpdates = 0
    private var bandTried = Date.distantPast
    /// Walks and runs of yesterday and today found in the walking distance.
    var detectedWalks: [DetectedWalk] = []
    /// Whether walks are offered as workouts too (You → Your activities). Off unless switched on: runs always are.
    var walkWorkouts: Bool { didSet { defaults.set(walkWorkouts, forKey: "walkWorkouts") } }
    /// Found walks the user already saved or turned down.
    private var answeredWalks: [DateInterval] {
        didSet { defaults.set(try? JSONEncoder().encode(answeredWalks), forKey: "answeredWalks") }
    }

    /// Permission to send food descriptions to Vita's server and OpenAI. Nothing is sent without it.
    var aiConsent: Bool { didSet { AppGroup.defaults.set(aiConsent, forKey: "aiConsent"); if !aiConsent { aiHealthConsent = false } } }
    /// Permission to also send a summary of your health data, for the coach. Separate, so that an earlier "Allow"
    /// that only spoke about food doesn't cover it.
    var aiHealthConsent: Bool { didSet { AppGroup.defaults.set(aiHealthConsent, forKey: "aiHealthConsent") } }
    /// The permission question was answered (either way). It's asked once: after a "Don't allow" the app shows a small
    /// "AI estimates are off · Turn on" line instead, and only asks again when the user taps Turn on.
    var aiConsentAsked: Bool { didSet { AppGroup.defaults.set(aiConsentAsked, forKey: "aiConsentAsked") } }
    /// Ask before the first AI request.
    var shouldAskAI: Bool { !aiConsent && !aiConsentAsked }
    /// Declined: show the "AI estimates are off" line where AI would be used.
    var aiDeclined: Bool { !aiConsent && aiConsentAsked }

    /// Your own OpenAI API key: the free alternative to the subscription for AI features. Only in this iPhone's
    /// Keychain; the iPhone calls OpenAI directly with it (OpenAIDirect), so it never reaches Vita's server.
    var ownOpenAIKey: String? {
        didSet { Keychain.set(Self.ownKeyAccount, ownOpenAIKey); ownKeyProblem = nil }
    }
    /// Set when OpenAI last refused your key or said it's out of credit; shown in You → AI features.
    var ownKeyProblem: OwnKeyProblem?
    private static let ownKeyAccount = "ownOpenAIKey"

    /// AI features (voice logging, AI calories and macros): the subscription or your own OpenAI key.
    var aiUnlocked: Bool { pro.isPro || ownOpenAIKey != nil }
    /// The subscription wins when there's both: the key is only used if the server doesn't accept the subscription.
    var aiAccess: AIAccess {
        AIAccess(transaction: pro.activeTransaction, ownKey: ownOpenAIKey)
    }

    let health = HealthManager()
    let isDemo: Bool
    /// `-voiceDemo`: voice logging as a Pro user, answered with sample meals instead of the mic and the server.
    let voiceDemo: Bool

    private let defaults = AppGroup.defaults

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-reset") {
            Keychain.set(Self.ownKeyAccount, nil)
            for key in ["profile", "hasOnboarded", "focusSleep", "notificationsOn", "healthConnected", "openAIKey", "meals", "skippedMeals", "freeAILogsLeft", "paywallShownDay", "sleepLogs", "sleepPromptedDay", "workoutLogs", "activitySince", "healthWorkoutsAsked", "activityPresets", "dishes", "checkInMinutes", "notificationsV2", "aiConsent", "aiConsentAsked", "aiHealthConsent", "takeaways", "aiNextUp", "uploadReminder", "reminders", "weighedAt", "answeredWalks", "walkWorkouts", "homeOrder", "bandPaired"] {
                AppGroup.defaults.removeObject(forKey: key)
            }
            BandHistory.erase()
        }
        isDemo = args.contains("-demo")
        let voiceDemo = args.contains("-voiceDemo")
        self.voiceDemo = voiceDemo
        let d = AppGroup.defaults
        profile = d.data(forKey: "profile").flatMap { try? JSONDecoder().decode(UserProfile.self, from: $0) } ?? UserProfile()
        loggedMeals = d.data(forKey: "meals").flatMap { try? JSONDecoder().decode([Meal].self, from: $0) } ?? []
        skippedMeals = d.stringArray(forKey: "skippedMeals") ?? []
        sleepLogs = d.data(forKey: "sleepLogs").flatMap { try? JSONDecoder().decode([SleepLog].self, from: $0) } ?? []
        sleepPromptedDay = d.string(forKey: "sleepPromptedDay") ?? ""
        workoutLogs = d.data(forKey: "workoutLogs").flatMap { try? JSONDecoder().decode([Workout].self, from: $0) } ?? []
        if d.object(forKey: "activitySince") == nil { d.set(Date.now, forKey: "activitySince") }
        activitySince = d.object(forKey: "activitySince") as? Date ?? .now
        activityPresets = SharedStore.activityPresets
        dishes = SharedStore.dishes
        // Notifications are now opt-in: switch off whatever an older version had on.
        if !d.bool(forKey: "notificationsV2") {
            d.set(false, forKey: "notificationsOn")
            d.set(true, forKey: "notificationsV2")
        }
        reminders = d.data(forKey: "reminders").flatMap(Reminder.decodeList)
            ?? Self.migratedReminders(d)
        weighedAt = d.object(forKey: "weighedAt") as? Date
        hasOnboarded = d.bool(forKey: "hasOnboarded")
        // -aiOff (screenshots): as after answering "Don't allow".
        aiConsent = (d.bool(forKey: "aiConsent") || voiceDemo) && !args.contains("-aiOff")
        aiConsentAsked = d.bool(forKey: "aiConsentAsked") || args.contains("-aiOff")
        aiHealthConsent = (d.bool(forKey: "aiHealthConsent") || voiceDemo) && !args.contains("-aiOff")
        focusSleep = d.bool(forKey: "focusSleep")
        healthConnected = d.bool(forKey: "healthConnected")
        // Leftovers of an older version: its own-key option (a different setting) and free-allowance counter.
        Keychain.set("openAIKey", nil)
        d.removeObject(forKey: "openAIKey")
        d.removeObject(forKey: "freeAILogsLeft")
        paywallShownDay = d.string(forKey: "paywallShownDay") ?? ""
        ownOpenAIKey = Keychain.get(Self.ownKeyAccount)
        answeredWalks = d.data(forKey: "answeredWalks").flatMap { try? JSONDecoder().decode([DateInterval].self, from: $0) } ?? []
        // -detectedWalk (screenshots) shows a walk, so it counts them.
        walkWorkouts = d.bool(forKey: "walkWorkouts") || args.contains("-detectedWalk")
        aiNextUp = d.data(forKey: "aiNextUp").flatMap { try? JSONDecoder().decode(AINextUp.self, from: $0) }
        if isDemo {
            seedDemo()
        } else {
            bandHistory = BandHistory.load()
            showBandHistory()
            bandBattery = bandHistory.battery
            bandState = !isBandPaired ? .notPaired : isBandFresh ? .synced : .syncing
        }
        // -detectedWalk (screenshots): a walk from yesterday waiting to be saved.
        if isDemo, args.contains("-detectedWalk"),
           let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now) {
            answeredWalks = []
            detectedWalks = [DetectedWalk(interval: DateInterval(start: yesterday.at(minutes: 13 * 60 + 25), duration: 55 * 60),
                                          meters: 4100)]
        }
        if voiceDemo { pro.demoPro = true }
    }

    /// The defaults, keeping the check-in and the single log reminder of earlier builds.
    private static func migratedReminders(_ d: UserDefaults) -> [Reminder] {
        struct Old: Decodable { var enabled: Bool; var kind: String; var minutes: Int; var weekdays: Set<Int> }
        var list = Reminder.defaults
        if let i = list.firstIndex(where: { $0.type == .checkIn }) {
            list[i].enabled = d.bool(forKey: "notificationsOn")
            list[i].minutes = d.object(forKey: "checkInMinutes") as? Int ?? list[i].minutes
        }
        if let old = d.data(forKey: "uploadReminder").flatMap({ try? JSONDecoder().decode(Old.self, from: $0) }) {
            let type: ReminderType = old.kind == "sleep" ? .logSleep : old.kind == "workout" ? .logWorkout : .logFood
            var r = Reminder.make(type, enabled: old.enabled)
            r.minutes = old.minutes
            r.weekdays = old.weekdays
            list.removeAll { $0.type == type || $0.type == .logFood }
            list.insert(r, at: 0)
        }
        return list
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
    /// Daily walking distance in meters, oldest first: the band's on days it counted steps, else Apple Health's.
    var walkHistory: [DayStat] {
        bySource(healthDistance) { Double($0.meters ?? Int(Double($0.steps) / Double(Plan.stepsPerKm) * 1000)) }
    }
    /// Daily steps, oldest first, with the same one-source-a-day rule.
    var stepHistory: [DayStat] { bySource(healthSteps) { Double($0.steps) } }

    /// One source per day, never added together.
    private func bySource(_ health: [DayStat], band value: (BandActivityDay) -> Double) -> [DayStat] {
        let cal = Calendar.current
        var byDay = Dictionary(health.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        for day in band.activityDays {
            if let activity = band.activity(on: day) { byDay[day] = value(activity) }
        }
        return byDay.sorted { $0.key < $1.key }.map { DayStat(date: $0.key, value: $0.value) }
    }

    /// Steps, calories burned and where they come from, for one day.
    func activity(on day: Date = .now) -> DayActivity {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        if let b = band.activity(on: day) {
            return DayActivity(date: start, steps: b.steps, activeCalories: b.activeCalories, meters: b.meters, source: .band)
        }
        let steps = healthSteps.first { cal.isDate($0.date, inSameDayAs: day) }.map { Int($0.value) } ?? 0
        let meters = healthDistance.first { cal.isDate($0.date, inSameDayAs: day) }.map { Int($0.value) } ?? 0
        return DayActivity(date: start, steps: steps > 0 ? steps : nil, activeCalories: nil,
                           meters: meters > 0 ? meters : nil, source: steps > 0 || meters > 0 ? .health : nil)
    }

    // MARK: Sleep quality and Recovery

    /// Your own points per part of the sleep score, adding up to 100. Empty keeps Vita's.
    var sleepWeights: [String: Int] = AppGroup.defaults.dictionary(forKey: "sleepWeights") as? [String: Int] ?? [:] {
        didSet {
            AppGroup.defaults.set(sleepWeights, forKey: "sleepWeights")
            updateNightScores()
        }
    }

    private var scoreWeights: [SleepScore.Part.Kind: Double] {
        Dictionary(sleepWeights.compactMap { key, value in SleepScore.Part.Kind(rawValue: key).map { ($0, Double(value)) } },
                   uniquingKeysWith: { $1 })
    }

    /// Sleep quality of the night that ended on the morning of `day`. Nil without the band, without a night, or
    /// once you've corrected that night by hand.
    func sleepScore(on day: Date = .now) -> SleepScore? {
        guard bandPaired, sleepLog(for: day) == nil else { return nil }
        return SleepScore(band: band, day: day, goal: plan.sleepHours, weights: scoreWeights)
    }

    /// Nil without the band or without a night for `day`; `score` stays nil until there are enough nights.
    func recovery(on day: Date = .now) -> Recovery? {
        guard bandPaired else { return nil }
        return Recovery(band: band, day: day, sleepGoal: plan.sleepHours, sleepWeights: scoreWeights)
    }

    /// Scores of every recorded night, worked out once rather than on every redraw.
    private func updateNightScores() {
        let goal = plan.sleepHours
        nightScores = Dictionary(band.recordedNights.compactMap { day -> (Date, NightScores)? in
            guard let recovery = Recovery(band: band, day: day, sleepGoal: goal, sleepWeights: scoreWeights) else { return nil }
            return (day, NightScores(sleep: recovery.sleepQuality.total, recovery: recovery.score,
                                     restingHeartRate: band.restingHeartRate(on: day)))
        }, uniquingKeysWith: { $1 })
    }

    /// Walked today, in meters.
    var walkMetersToday: Int { Int(walkHistory.last.map { Calendar.current.isDateInToday($0.date) ? $0.value : 0 } ?? 0) }
    var walkedKmToday: Double { Double(walkMetersToday) / 1000 }
    /// Days of history kept for Trends (about six months).
    static let historyDays = 182

    /// Recent nights: what you entered by hand, otherwise what Health measured, otherwise your usual night.
    var sleepHistory: [DayStat] {
        let manual = Dictionary(sleepLogs.map { ($0.day, $0.hours) }, uniquingKeysWith: { $1 })
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let usual = usualSleepHours
        let measuredByDay = Dictionary(healthSleep.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        return (0..<Self.historyDays).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let measured = measuredByDay[day] ?? 0
            let value = manual[Self.dayKey(day)] ?? (measured > 0 ? measured : (assumesSleep(on: day) ? usual : 0))
            return DayStat(date: day, value: value)
        }
    }

    /// Hours between the usual bedtime and wake-up time.
    var usualSleepHours: Double {
        let minutes = (profile.wakeMinutes - profile.bedMinutes + 24 * 60) % (24 * 60)
        return minutes == 0 ? plan.sleepHours : Double(minutes) / 60
    }

    /// Nights with nothing recorded count as your usual night: from the day you started, once you're up.
    private func assumesSleep(on day: Date) -> Bool {
        let cal = Calendar.current
        guard !isDemo, cal.startOfDay(for: day) >= cal.startOfDay(for: activitySince) else { return false }
        return !cal.isDateInToday(day) || Date.now.minutesSinceMidnight >= profile.wakeMinutes
    }

    /// Where the night that ended on the morning of `day` comes from.
    func sleepSource(for day: Date) -> WidgetSnapshot.SleepSource {
        if sleepLog(for: day) != nil { return .saved }
        let measured = healthSleep.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        return measured > 0 ? .measured : .assumed
    }

    var lastNightSleep: Double { sleepHistory.last.map { Calendar.current.isDateInToday($0.date) ? $0.value : 0 } ?? 0 }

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
            let times = loggedMeals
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

    func presetDone(_ preset: ActivityPreset, on day: Date = .now) -> Bool {
        workoutLogs.contains { $0.presetID == preset.id && Calendar.current.isDate($0.date, inSameDayAs: day) }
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
        let sleep = sleepHistory.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        let walk = walkHistory.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        let steps = stepHistory.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
        return score(meals: dayMeals, sleep: sleep, walkMeters: Int(walk), steps: Int(steps),
                     workoutMinutes: workoutMinutes(on: day), progress: progress)
    }

    private func score(meals dayMeals: [Meal], sleep: Double, walkMeters: Int, steps: Int, workoutMinutes: Int,
                       progress: Double) -> VitaScore {
        let p = plan
        return VitaScore.make(.init(
            sleepHours: sleep, sleepGoal: p.sleepHours,
            // Only the ratio counts, so steps go in as they are when there's a count.
            walkMeters: steps > 0 ? steps : walkMeters, walkGoalMeters: steps > 0 ? p.stepGoal : p.walkMeters,
            calories: dayMeals.reduce(0) { $0 + $1.calories }, calorieGoal: p.calories,
            protein: dayMeals.reduce(0) { $0 + $1.protein }, proteinGoal: p.protein,
            mealHealth: dayMeals.isEmpty ? nil : Double(dayMeals.reduce(0) { $0 + $1.healthScore }) / Double(dayMeals.count),
            dayProgress: progress, focusSleep: focusSleep,
            workoutMinutes: workoutMinutes, workoutTarget: dailyWorkoutTarget))
    }

    // MARK: Stats

    var insightGoals: InsightGoals {
        let p = plan
        return InsightGoals(sleepHours: p.sleepHours, walkMeters: p.walkMeters, steps: p.stepGoal,
                            calories: p.calories, protein: p.protein,
                            weeklyWorkoutMinutes: p.weeklyActiveMinutes)
    }

    /// One summary per day from the first recorded data (at most a year back) to today, oldest first.
    func daySummaries() -> [DaySummary] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let sleep = Dictionary(sleepHistory.filter { $0.value > 0 }.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { $1 })
        let walks = Dictionary(walkHistory.filter { $0.value > 0 }.map { (cal.startOfDay(for: $0.date), Int($0.value)) }, uniquingKeysWith: { $1 })
        let stepsByDay = Dictionary(stepHistory.filter { $0.value > 0 }.map { (cal.startOfDay(for: $0.date), Int($0.value)) }, uniquingKeysWith: { $1 })
        let mealsByDay = Dictionary(grouping: meals) { cal.startOfDay(for: $0.date) }
        let minutesByDay = Dictionary(grouping: workouts) { cal.startOfDay(for: $0.date) }.mapValues { $0.reduce(0) { $0 + $1.minutes } }
        let firstData = (Array(sleep.keys) + Array(walks.keys) + Array(stepsByDay.keys) + Array(mealsByDay.keys) + Array(minutesByDay.keys)).min() ?? today
        let start = max(firstData, cal.date(byAdding: .day, value: -365, to: today) ?? firstData)
        let progress = dayProgress

        var out: [DaySummary] = []
        var day = start
        while day <= today {
            let dayMeals = mealsByDay[day] ?? []
            let s = sleep[day] ?? 0, st = walks[day] ?? 0, w = minutesByDay[day] ?? 0
            let steps = stepsByDay[day] ?? 0
            let hasData = !dayMeals.isEmpty || s > 0 || st > 0 || steps > 0 || w > 0
            let score = hasData ? score(meals: dayMeals, sleep: s, walkMeters: st, steps: steps, workoutMinutes: w,
                                        progress: day == today ? progress : 1) : nil
            let night = nightScores[day]
            out.append(DaySummary(date: day, score: score, sleepHours: s, walkMeters: st, steps: steps, workoutMinutes: w,
                                  calories: dayMeals.reduce(0) { $0 + $1.calories },
                                  protein: dayMeals.reduce(0) { $0 + $1.protein }, mealCount: dayMeals.count,
                                  activeCalories: band.activity(on: day)?.activeCalories,
                                  sleepScore: night.flatMap { sleepLog(for: day) == nil ? $0.sleep : nil }, recovery: night?.recovery,
                                  restingHeartRate: night?.restingHeartRate))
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

    private var coachContext: Coach.Context {
        .init(profile: effectiveProfile, plan: plan, focusSleep: focusSleep,
              caloriesToday: caloriesToday, proteinToday: proteinToday,
              loggedTypes: doneMealsToday,
              walkMeters: walkMetersToday, lastNightSleep: lastNightSleep,
              daysWithoutWorkout: daysWithoutWorkout, workedOutToday: workoutMinutes(on: .now) > 0,
              mealsToday: todayMeals)
    }

    var suggestions: [Suggestion] { Coach.suggestions(coachContext) }

    /// Home's "Next up" card.
    var nextUp: Suggestion { Coach.nextUp(coachContext) }

    // MARK: AI next up

    /// The AI's idea for Home's next meal, with what it's for and the ideas shown so far.
    struct AINextUp: Codable, Equatable {
        /// Day, meal and meals logged today: a new idea only when one of them changes.
        var key: String
        var meal: MealType
        var idea: MealIdea
        var shown: [String]
    }

    /// Ideas after the first one, per meal.
    static let maxOtherIdeas = 3

    private(set) var aiNextUp: AINextUp? {
        didSet { AppGroup.defaults.set(try? JSONEncoder().encode(aiNextUp), forKey: "aiNextUp") }
    }
    private(set) var aiNextUpLoading = false

    /// When an AI idea applies to `s`: a meal, AI features with AI permission (never asked from Home), not the demo.
    func aiNextUpKey(for s: Suggestion) -> String? {
        guard s.kind == .meal, let meal = s.meal, aiUnlocked, aiConsent, !isDemo || voiceDemo else { return nil }
        return "\(Self.dayKey(.now))|\(meal.rawValue)|\(todayMeals.count)"
    }

    /// The AI idea for `s`, if there is one for it.
    func aiIdea(for s: Suggestion) -> AINextUp? {
        guard let key = aiNextUpKey(for: s), let ai = aiNextUp, ai.key == key else { return nil }
        return ai
    }

    func canAskAnotherIdea(for s: Suggestion) -> Bool {
        guard let ai = aiIdea(for: s) else { return false }
        return ai.shown.count <= Self.maxOtherIdeas
    }

    /// Fetches the AI idea for Home's next meal when it's due (or, with `another`, a different one). Errors keep the
    /// free suggestion, silently.
    func loadAINextUp(another: Bool = false) async {
        let s = nextUp
        guard let key = aiNextUpKey(for: s), let meal = s.meal, !aiNextUpLoading else { return }
        let current = aiNextUp?.key == key ? aiNextUp : nil
        if another {
            guard let current, current.shown.count <= Self.maxOtherIdeas else { return }
        } else if current != nil {
            return
        }
        aiNextUpLoading = true
        defer { aiNextUpLoading = false }
        let shown = current?.shown ?? []
        let request = nextUpRequest(for: meal, exclude: Array(shown.suffix(NextUpRequest.maxExclude)))
        let result: MealIdeaResult
        if voiceDemo {
            result = await Self.demoIdea(request)
        } else {
            result = await FoodAnalyzer.nextUp(request, access: aiAccess)
        }
        switch result {
        case .ok(let idea):
            // Still the same meal and day once it's back.
            guard aiNextUpKey(for: nextUp) == key else { return }
            aiNextUp = AINextUp(key: key, meal: meal, idea: idea, shown: shown + [idea.name])
        case .keyProblem(let problem):
            ownKeyProblem = problem
        case .needsPro, .unavailable:
            break
        }
    }

    private func nextUpRequest(for meal: MealType, exclude: [String]) -> NextUpRequest {
        let p = plan
        let avoid = profile.avoidFoods.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: ", ")
        let remaining = max(p.calories - caloriesToday, 0)
        let kcal = meal == .snack
            ? min(Coach.targetCalories(for: .snack, plan: p), remaining)
            : min(Coach.targetCalories(for: meal, plan: p), max(remaining, 200))
        return NextUpRequest(
            meal: meal.rawValue, kcal: kcal,
            protein: Coach.targetProtein(for: meal, plan: p, proteinToday: proteinToday),
            eaten: todayMeals.suffix(12).map { NextUpRequest.Eaten(title: String($0.title.prefix(60)), kcal: $0.calories) },
            dishes: [],
            avoid: avoid.isEmpty ? nil : String(avoid.prefix(NextUpRequest.avoidLimit)),
            exclude: exclude)
    }

    /// `-voiceDemo`: a fixed idea per meal, the next one for "Another idea".
    private static func demoIdea(_ request: NextUpRequest) async -> MealIdeaResult {
        try? await Task.sleep(for: .seconds(1.2))
        let ideas: [MealIdea] = switch MealType(rawValue: request.meal) ?? .lunch {
        case .breakfast: [
            MealIdea(name: "Eggs on toast", kcal: 380, protein: 22, reason: "Protein early keeps you full until lunch", fromMyDishes: false),
            MealIdea(name: "Oats with yogurt and berries", kcal: 420, protein: 24, reason: "Like your yogurt bowl, with more staying power", fromMyDishes: false),
        ]
        case .lunch: [
            MealIdea(name: "Poke bowl", kcal: 600, protein: 32, reason: "Fits your lunch budget with plenty of protein", fromMyDishes: false),
            MealIdea(name: "Chicken and quinoa salad", kcal: 580, protein: 42, reason: "Close to your usual chicken and rice, lighter", fromMyDishes: false),
        ]
        case .dinner: [
            MealIdea(name: "Salmon with potatoes", kcal: 620, protein: 40, reason: "Covers the protein you still need today", fromMyDishes: false),
            MealIdea(name: "Baked cod with sweet potato", kcal: 520, protein: 38, reason: "Light, and the carbs help you sleep", fromMyDishes: false),
        ]
        case .snack: [
            MealIdea(name: "Greek yogurt with walnuts", kcal: 230, protein: 16, reason: "A light snack with some protein", fromMyDishes: false),
            MealIdea(name: "Apple with peanut butter", kcal: 250, protein: 7, reason: "Keeps you going until dinner", fromMyDishes: false),
        ]
        }
        let shown = Set(request.exclude.map { $0.lowercased() })
        let fresh = ideas.filter { !shown.contains($0.name.lowercased()) }
        return .ok(fresh.first ?? ideas[request.exclude.count % ideas.count])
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

    // MARK: Week

    /// Monday to Sunday of this week.
    var weekDays: [Date] {
        let cal = Calendar.vita
        guard let start = cal.dateInterval(of: .weekOfYear, for: .now)?.start else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    /// Sleep, move and food for each day, keyed by start of day.
    func dayMarks(_ days: [DaySummary]) -> [Date: Insights.DayMarks] {
        let cal = Calendar.vita, goals = insightGoals, now = Date.now
        return Dictionary(days.map { (cal.startOfDay(for: $0.date), Insights.marks($0, goals: goals, today: now, calendar: cal)) },
                          uniquingKeysWith: { $1 })
    }

    /// Nudges the night that ended on the morning of `day` by `minutes`, starting from what's known (or the usual night).
    func adjustSleep(on day: Date = .now, by minutes: Int) {
        let known = sleepHours(for: day)
        let current = known > 0 ? known : usualSleepHours
        let hours = min(max((current * 60 + Double(minutes)).rounded() / 60, 0), 14)
        logSleep(hours: hours, quality: sleepLog(for: day)?.quality, for: day)
    }

    /// Logs a usual activity on `day`, or undoes it if it's already logged that day.
    func togglePreset(_ preset: ActivityPreset, on day: Date = .now) {
        let cal = Calendar.current
        if let i = workoutLogs.lastIndex(where: { $0.presetID == preset.id && cal.isDate($0.date, inSameDayAs: day) }) {
            workoutLogs.remove(at: i)
        } else {
            let end = cal.isDateInToday(day) ? Date.now : day.at(minutes: 18 * 60 + preset.minutes)
            workoutLogs = Array(workoutLogs.suffix(500)) + [preset.workout(at: end, weightKg: profile.weightKg)]
            entriesLogged += 1
        }
        refreshNudges()
    }

    // MARK: Actions

    func addMeal(_ meal: Meal) {
        loggedMeals.append(meal)
        entriesLogged += 1
        refreshNudges()
    }

    /// Now for today (or the meal's usual time if that was over two hours ago: breakfast logged in the
    /// evening); for a past day, that day's usual time for the meal.
    func mealDate(_ type: MealType, on day: Date) -> Date {
        if Calendar.current.isDateInToday(day) {
            guard type != .snack else { return .now }
            let usual = day.at(minutes: usualMinutes(type))
            return usual < Date.now.addingTimeInterval(-2 * 3600) ? usual : .now
        }
        return day.at(minutes: usualMinutes(type))
    }

    private func usualMinutes(_ type: MealType) -> Int {
        switch type {
        case .breakfast: profile.breakfastMinutes
        case .lunch: profile.lunchMinutes
        case .dinner: profile.dinnerMinutes
        case .snack: 16 * 60 + 30
        }
    }

    func meals(on day: Date) -> [Meal] {
        meals.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }

    func workouts(on day: Date) -> [Workout] {
        workouts.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
    }

    func deleteMeal(_ meal: Meal) {
        loggedMeals.removeAll { $0.id == meal.id }
        refreshNudges()
    }

    func connectHealth() async {
        healthConnected = await health.requestAuthorization()
        startBackgroundUpdates()
        await refreshHealth()
    }

    /// iOS is asked for permission once something is on: after onboarding (or on the first open after updating).
    /// Not with sample data: the alert would cover screenshots.
    func askForReminderPermission() async {
        guard hasOnboarded, reminders.contains(where: \.enabled), !isDemo, !voiceDemo,
              await NotificationManager.authorizationStatus() == .notDetermined,
              await NotificationManager.requestAuthorization() else { return }
        refreshNudges()
    }

    func refreshHealth() async {
        if !isDemo, healthConnected {
            async let walks = health.dailyDistance(days: Self.historyDays)
            async let steps = health.dailySteps(days: Self.historyDays)
            let week = Self.weekSoFar()
            async let lastWeekWalk = health.distance(from: week.lastWeekStart, to: week.sameMomentLastWeek)
            healthDistance = await walks
            healthSteps = await steps
            walkLastWeekByNow = await lastWeekWalk
            let cal = Calendar.current
            if let since = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: .now)) {
                detectedWalks = WalkDetector.found(minutes: await health.minuteDistance(since: since), now: .now)
            }
        }
        updateWidget()
    }

    /// Shows Apple's permission sheet for anything added since Health was connected (steps). iOS only shows it for
    /// types it hasn't asked about, so calling this again does nothing. Only from the foreground.
    func askForNewHealthPermissions() async {
        guard healthConnected, !isDemo, !voiceDemo else { return }
        _ = await health.requestAuthorization()
    }

    // MARK: Band

    /// A band is set up on this iPhone. Without one, Home hides the Body card and Recovery.
    var bandPaired: Bool { bandState != .notPaired }

    /// Saved choice; before there is one, a band that was already allowed or read counts.
    private var isBandPaired: Bool {
        defaults.object(forKey: "bandPaired") as? Bool ?? (BandSync.isAllowed || bandHistory.lastSync != nil)
    }

    private var isBandFresh: Bool {
        bandLastSync.map { Date.now.timeIntervalSince($0) < BandState.freshFor } ?? false
    }

    /// "Connect your band": remembers it and reads it. The first time, iOS asks for Bluetooth.
    func pairBand() async {
        if isDemo {
            bandState = .synced
            bandBattery = BandDemo.battery
            return
        }
        defaults.set(true, forKey: "bandPaired")
        bandState = .syncing
        await syncBand(force: true)
    }

    /// Stops reading the band. What was already read stays.
    func forgetBand() {
        bandState = .notPaired
        bandBattery = nil
        guard !isDemo else { return }
        BandSync.forgetPeripheral()
        defaults.set(false, forKey: "bandPaired")
        bandHistory.battery = nil
        bandHistory.save()
    }

    /// Reads the band, retrying for about 30 s before giving up. Does nothing without a paired band.
    /// `force` (a tap on "Sync") skips the once-a-minute limit.
    func syncBand(force: Bool = false, giveUpAfter: TimeInterval = BandState.giveUpAfter) async {
        guard !isDemo, !isSyncingBand else { return }
        guard isBandPaired else { bandState = .notPaired; return }
        guard force || Date.now.timeIntervalSince(bandTried) > 60 else { return }
        isSyncingBand = true
        defer { isSyncingBand = false }
        bandState = .syncing
        let started = Date.now
        let days = bandHistory.daysToRead(now: .now)
        var result: BandSync.Result?
        while true {
            result = await BandSync().read(days: days)
            if result != nil || Date.now.timeIntervalSince(started) >= giveUpAfter { break }
            try? await Task.sleep(for: .seconds(2))
            if !isBandPaired { break }
        }
        bandTried = .now
        // Forgotten while we were reading.
        guard isBandPaired else { bandState = .notPaired; return }
        guard let result else { bandState = .failed; return }
        SharedStore.widgetSyncFailed = false
        // Animated, so the numbers on Home roll to their new values.
        withAnimation(.smooth(duration: 0.8)) {
            bandHistory.merge(heart: result.heart, nights: result.nights, at: .now)
            bandHistory.merge(hrv: result.hrv, stress: result.stress, at: .now)
            bandHistory.merge(activity: result.activity, at: .now)
            if let battery = result.battery { bandHistory.battery = battery }
            bandBattery = bandHistory.battery
            showBandHistory()
            bandState = .synced
            bandUpdates += 1
        }
        bandHistory.save()
        updateWidget()
    }

    /// Sync on the lock screen widget: runs with the app closed, in the short time iOS gives it. One try.
    func syncBandFromWidget() async {
        guard SharedStore.widgetSyncStarted.map({ Date.now.timeIntervalSince($0) > 45 }) ?? true else { return }
        SharedStore.widgetSyncStarted = .now
        SharedStore.widgetSyncFailed = false
        SharedStore.reloadWidgets()
        reloadShared()
        // Loaded first, or the widgets would be saved without today's walking.
        await refreshHealth()
        let before = bandLastSync
        await syncBand(force: true, giveUpAfter: 0)
        // Already syncing in the app: wait for that one.
        while isSyncingBand { try? await Task.sleep(for: .milliseconds(500)) }
        SharedStore.widgetSyncFailed = bandLastSync == before
        SharedStore.widgetSyncStarted = nil
        updateWidget()
    }

    /// While the app is in front: reads the band now, and again once the data is 15 minutes old. After a failure it
    /// waits for the next open or a tap, so the dot doesn't keep switching between red and yellow.
    func keepBandFresh() async {
        guard !isDemo else { return }
        // Its own task: leaving the foreground must not cut a read short and count it as a failure.
        await Task { await syncBand() }.value
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            if bandState == .synced, !isBandFresh { await Task { await syncBand() }.value }
        }
    }

    /// Band nights also count as measured sleep for the score, the week's dots, Stats and the widgets.
    private func showBandHistory() {
        band = BandData(heart: bandHistory.heart, nights: bandHistory.nights,
                        hrv: bandHistory.hrv ?? [], stress: bandHistory.stress ?? [],
                        activity: bandHistory.activity ?? [])
        healthSleep = bandHistory.nights.map { DayStat(date: Calendar.current.startOfDay(for: $0.end), value: $0.asleepHours) }
        updateNightScores()
    }

    /// Steps hour by hour, from the day's one source. Ask again after `bandUpdates` changes.
    func loadHourlySteps(for day: Date) async {
        let cal = Calendar.current
        let day = cal.startOfDay(for: day)
        let slots = band.activitySlots(on: day)
        if !slots.isEmpty {
            hourlySteps[day] = Dictionary(grouping: slots) { cal.dateInterval(of: .hour, for: $0.date)?.start ?? $0.date }
                .map { DayStat(date: $0.key, value: Double($0.value.reduce(0) { $0 + $1.steps })) }
                .sorted { $0.date < $1.date }
        } else if isDemo {
            let total = healthSteps.first { cal.isDate($0.date, inSameDayAs: day) }?.value ?? 0
            hourlySteps[day] = BandDemo.hourlyWalk(total: total, on: day)
        } else if healthConnected {
            let hours = await health.hourlySteps(on: day)
            guard !Task.isCancelled else { return }
            hourlySteps[day] = hours
        }
    }

    /// Walking hour by hour for Home's Activity section.
    func loadHourlyWalk(for day: Date) async {
        let day = Calendar.current.startOfDay(for: day)
        let slots = band.activitySlots(on: day)
        if !slots.isEmpty, !isDemo {
            let cal = Calendar.current
            hourlyWalk[day] = Dictionary(grouping: slots) { cal.dateInterval(of: .hour, for: $0.date)?.start ?? $0.date }
                .map { DayStat(date: $0.key, value: Double($0.value.reduce(0) { $0 + $1.meters })) }
                .sorted { $0.date < $1.date }
        } else if isDemo {
            let total = walkHistory.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0
            hourlyWalk[day] = BandDemo.hourlyWalk(total: total, on: day)
        } else if healthConnected {
            let hours = await health.hourlyDistance(on: day)
            guard !Task.isCancelled else { return }
            hourlyWalk[day] = hours
        }
    }

    func refreshNudges() {
        guard hasOnboarded else { return }
        let planned = ReminderPlanner.plan(reminders, reminderContext)
        // Chain so overlapping re-plans never interleave their remove/add calls.
        let previous = nudgeTask
        nudgeTask = Task {
            await previous?.value
            await NotificationManager.schedule(planned)
        }
        updateWidget()
    }

    var reminderContext: ReminderContext {
        ReminderContext(
            now: .now, mealsToday: doneMealsToday,
            sleptLogged: todaySleepLog != nil || sleepSource(for: .now) == .measured,
            workedOutToday: workoutMinutes(on: .now) > 0, weighedAt: weighedAt,
            lastWorkout: max(workouts.last?.date ?? .distantPast, activitySince),
            bedMinutes: profile.bedMinutes, todaySummary: todaySummary, weekSummary: weekRecap)
    }

    /// "Sleep 7h 20m a night, walking goal met 4 days, 3 workouts."
    private var weekRecap: String {
        let start = Self.weekSoFar().start
        let nights = sleepHistory.filter { $0.date >= start && $0.value > 0 }.map(\.value)
        let walked = stepHistory.filter { $0.date >= start && Int($0.value) >= plan.stepGoal }.count
        let count = weekWorkouts.count
        var parts: [String] = []
        if !nights.isEmpty { parts.append("Sleep \(Coach.formatHours(nights.reduce(0, +) / Double(nights.count))) a night") }
        if healthConnected || !band.activityDays.isEmpty { parts.append("step goal met \(walked) \(walked == 1 ? "day" : "days")") }
        parts.append("\(count) \(count == 1 ? "workout" : "workouts")")
        let text = parts.joined(separator: ", ") + "."
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The weigh-in reminder's sheet: saving counts as weighing in, changed or not.
    func logWeight(_ kg: Double) {
        profile.weightKg = kg
        weighedAt = .now
        entriesLogged += 1
        refreshNudges()
    }

    /// "5.4 km walked · Gym 30 min · slept 7h 30m · 1,450 kcal logged"
    var todaySummary: String {
        var parts = ["\(formatKm(walkedKmToday)) walked"]
        let today = workouts(on: .now)
        parts.append(today.isEmpty ? "no workout" : today.map { $0.note ?? "\($0.kind.title) \($0.minutes) min" }.joined(separator: ", "))
        if lastNightSleep > 0 { parts.append("slept \(Coach.formatHours(lastNightSleep))") }
        parts.append(caloriesToday > 0 ? "\(caloriesToday.formatted()) kcal logged" : "no food logged")
        return parts.joined(separator: " · ")
    }

    /// Picks up sleep and workouts saved from the widgets while the app wasn't running.
    func reloadShared() {
        let sleep = SharedStore.sleepLogs, workouts = SharedStore.workoutLogs, presets = SharedStore.activityPresets
        if sleep != sleepLogs { sleepLogs = sleep }
        if workouts != workoutLogs { workoutLogs = workouts }
        if presets != activityPresets { activityPresets = presets }
        let shared = SharedStore.meals
        if shared != loggedMeals { loggedMeals = shared }
    }

    // MARK: Background

    /// Health wakes the app when new walking data arrives; we re-plan reminders and refresh the widget.
    func startBackgroundUpdates() {
        guard healthConnected, !isDemo else { return }
        health.observeChanges {
            await AppState.shared.backgroundRefresh()
        }
    }

    func backgroundRefresh() async {
        reloadShared()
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

    func openVoiceLog(_ type: MealType?, record: Bool = false) {
        pendingVoiceLog = VoiceLogRequest(meal: type, record: record)
    }

    func openWorkoutLog() {
        pendingWorkoutLog = true
    }

    // MARK: Workouts

    var workouts: [Workout] { (workoutLogs + healthWorkouts).sorted { $0.date < $1.date } }

    var weekWorkouts: [Workout] {
        guard let week = Calendar.vita.dateInterval(of: .weekOfYear, for: .now) else { return [] }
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

    func workoutHistory(days: Int) -> [DayStat] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayStat(date: day, value: Double(workoutMinutes(on: day)))
        }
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

    func logPreset(_ preset: ActivityPreset) {
        workoutLogs = Array(workoutLogs.suffix(500)) + [preset.workout(weightKg: profile.weightKg)]
        entriesLogged += 1
        refreshNudges()
    }

    func deleteWorkout(_ workout: Workout) {
        workoutLogs.removeAll { $0.id == workout.id }
        refreshNudges()
    }

    // MARK: Found walks

    var walkSuggestion: DetectedWalk? {
        // The screenshots' sample walk, which the sample band data would otherwise replace.
        if isDemo, !detectedWalks.isEmpty {
            return WalkDetector.suggestion(from: detectedWalks, answered: answeredWalks, logged: workouts)
        }
        // From yesterday on: the card only says "Today" or "Yesterday".
        let since = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: .now)) ?? .now
        let slots = band.activityDays.filter { $0 >= since }.flatMap { band.activitySlots(on: $0) }
        let found = WalkDetector.combined(slots: slots, heart: band.heart(from: since, to: .now),
                                          phone: detectedWalks, now: .now)
        return WalkDetector.suggestion(from: walkWorkouts ? found : found.filter { $0.looksLike == .run },
                                       answered: answeredWalks, logged: workouts)
    }

    /// Saves a found walk, as found or with what was changed in the log sheet. Its start time is kept unless
    /// another day was picked, and its distance only for activities that cover ground on that same day.
    func saveWalk(_ walk: DetectedWalk, as kind: WorkoutKind, minutes: Int? = nil, on day: Date? = nil) {
        let minutes = minutes ?? walk.minutes
        let sameDay = day.map { Calendar.current.isDate($0, inSameDayAs: walk.interval.start) } ?? true
        let start = sameDay ? walk.interval.start
            : Calendar.current.isDateInToday(day ?? .now) ? Date.now.addingTimeInterval(-Double(minutes * 60))
            : (day ?? .now).at(minutes: 18 * 60)
        let kcal = Int((kind.met * profile.weightKg * Double(minutes) / 60).rounded())
        workoutLogs = Array(workoutLogs.suffix(500)) + [Workout(
            date: start, kind: kind, minutes: minutes, calories: kcal,
            distanceKm: sameDay && ActivityPreset.hasDistance(kind) ? walk.meters / 1000 : nil)]
        answerWalk(walk)
        entriesLogged += 1
        refreshNudges()
    }

    /// Don't ask about this one again (saved, or closed).
    func answerWalk(_ walk: DetectedWalk) {
        answeredWalks = Array(answeredWalks.suffix(20)) + [walk.interval]
    }

    // MARK: Sleep check-in

    var todaySleepLog: SleepLog? { sleepLog(for: .now) }

    /// What was entered by hand for the night ending on the morning of `day`.
    func sleepLog(for day: Date) -> SleepLog? { sleepLogs.first { $0.day == Self.dayKey(day) } }

    /// Sleep for the night ending on the morning of `day` (0 when unknown).
    func sleepHours(for day: Date) -> Double {
        sleepHistory.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0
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
        sleepLogs = Array(sleepLogs.filter { $0.day != key }.suffix(60)) + [SleepLog(day: key, hours: hours, quality: quality)]
        if Calendar.current.isDateInToday(day) { sleepPromptedDay = key }
        entriesLogged += 1
        refreshNudges()
    }

    /// Drops what was entered by hand, so the band's night counts again.
    func clearSleepLog(for day: Date) {
        sleepLogs.removeAll { $0.day == Self.dayKey(day) }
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

    /// Analyzes a meal (AI with AI features, built-in food list otherwise) and returns whether to offer
    /// AI features: after a log without them, at most once a day.
    func analyzeFood(_ text: String) async -> ([FoodAnalysis], offerPro: Bool) {
        // AI features without AI permission: built-in food list, and no paywall.
        if aiUnlocked, !aiConsent { return (LocalFoodEstimator.estimateMeals(text), false) }
        let r = await FoodAnalyzer.analyze(text, access: aiAccess)
        if r.needsPro, pro.isPro { await pro.refresh() }  // server says the subscription lapsed
        if let problem = r.keyProblem { ownKeyProblem = problem }
        let today = Self.dayKey(.now)
        let offer = r.needsPro && !aiUnlocked && paywallShownDay != today
        if offer { paywallShownDay = today }
        return (r.meals, offer)
    }

    /// A voice log: audio → meals via the hosted AI (AI features with AI permission). A lapsed subscription
    /// refreshes Pro so the sheet can show the paywall.
    func analyzeFood(audio: Data) async -> VoiceFoodResult {
        if voiceDemo { return await Self.voiceDemoMeals() }
        let r = await FoodAnalyzer.analyze(audio: audio, access: aiAccess)
        if case .needsPro = r, pro.isPro { await pro.refresh() }
        if case .keyProblem(let problem) = r { ownKeyProblem = problem }
        return r
    }

    /// What the AI returns for "Ayer desayuné tostadas con aceite y un café con leche y cené una tortilla con
    /// ensalada, y hoy he comido macarrones con pollo".
    private static func voiceDemoMeals() async -> VoiceFoodResult {
        try? await Task.sleep(for: .seconds(1))
        let cal = Calendar.current
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: .now))
        return .meals([
            FoodAnalysis(title: "Tostadas y café", items: [
                FoodItem(name: "Tostadas de pan con aceite", calories: 290, protein: 7, carbs: 38, fat: 12),
                FoodItem(name: "Café con leche", calories: 90, protein: 5, carbs: 8, fat: 4),
            ], healthScore: 6, type: .breakfast, dish: "Tostadas con aceite y un café con leche", day: yesterday),
            FoodAnalysis(title: "Tortilla y ensalada", items: [
                FoodItem(name: "Tortilla de patatas", calories: 360, protein: 13, carbs: 24, fat: 23),
                FoodItem(name: "Ensalada verde", calories: 90, protein: 2, carbs: 6, fat: 7),
            ], healthScore: 6, type: .dinner, dish: "Una tortilla con ensalada", day: yesterday),
            FoodAnalysis(title: "Macarrones con pollo", items: [
                FoodItem(name: "Macarrones con tomate", calories: 480, protein: 15, carbs: 82, fat: 9),
                FoodItem(name: "Pechuga de pollo", calories: 220, protein: 40, carbs: 0, fat: 6),
            ], healthScore: 7, type: .lunch, dish: "Macarrones con pollo", day: nil),
        ])
    }

    /// This onboarding run, for the free dish dictation's per-run recording cap on the server.
    let onboardingRun = UUID()

    /// Onboarding, "What do you usually eat?": the recording → dishes (sample dishes with `-voiceDemo`).
    func onboardingDishes(audio: Data, session: UUID? = nil) async -> VitaAPI.DishesResult {
        if voiceDemo {
            try? await Task.sleep(for: .seconds(2.5))
            return .ok([
                Dish(name: "Oatmeal with banana", meal: .breakfast, calories: 380, protein: 12, carbs: 64, fat: 8, healthScore: 9),
                Dish(name: "Toast with tomato and ham", meal: .breakfast, calories: 360, protein: 18, carbs: 40, fat: 12),
                Dish(name: "Chicken with rice", meal: .lunch, alsoMeal: .dinner, calories: 620, protein: 45, carbs: 70, fat: 14, healthScore: 8),
                Dish(name: "Chicken with salad", meal: .lunch, alsoMeal: .dinner, calories: 420, protein: 42, carbs: 12, fat: 20, healthScore: 9),
                Dish(name: "Lentil stew", meal: .lunch, calories: 520, protein: 26, carbs: 70, fat: 12, healthScore: 9),
                Dish(name: "Pasta bolognese", meal: .lunch, alsoMeal: .dinner, calories: 720, protein: 34, carbs: 92, fat: 22),
                Dish(name: "Salmon with vegetables", meal: .dinner, calories: 540, protein: 38, carbs: 18, fat: 32, healthScore: 9),
                Dish(name: "Spanish omelette", meal: .dinner, calories: 480, protein: 20, carbs: 30, fat: 30),
                Dish(name: "Greek yogurt with nuts", meal: .snack, calories: 260, protein: 16, carbs: 14, fat: 15, healthScore: 8),
            ])
        }
        return await VitaAPI.onboardingDishes(audio: audio, session: session ?? onboardingRun)
    }

    /// "Foods you don't eat": the recording → food names (a sample with `-voiceDemo`).
    func avoidFoods(audio: Data) async -> VitaAPI.AvoidResult {
        if voiceDemo {
            try? await Task.sleep(for: .seconds(1.5))
            return .ok(["Pork", "Seafood", "Lactose", "Mushrooms"])
        }
        return await VitaAPI.avoidFoods(audio: audio, transaction: aiAccess.transaction)
    }

    /// Adds to the foods you don't eat, skipping ones already there.
    func addAvoidFoods(_ new: [String]) {
        var names = Set(profile.avoidFoods.map { $0.lowercased() })
        profile.avoidFoods += new.filter { names.insert($0.lowercased()).inserted }
    }

    /// Adds dishes to My dishes, skipping names you already have.
    func addDishes(_ new: [Dish]) {
        var names = Set(dishes.map { $0.name.lowercased() })
        let fresh = new.filter { names.insert($0.name.lowercased()).inserted }
        dishes += fresh
    }

    func completeOnboarding() {
        hasOnboarded = true
        refreshNudges()
        Task { await askForReminderPermission() }
    }

    func resetAll() {
        loggedMeals = []
        dishes = []
        skippedMeals = []
        sleepLogs = []
        sleepPromptedDay = ""
        workoutLogs = []
        activitySince = .now
        focusSleep = false
        profile = UserProfile()
        hasOnboarded = false
        aiConsent = false
        aiConsentAsked = false
        ownOpenAIKey = nil
        aiNextUp = nil
        weighedAt = nil
        sleepWeights = [:]
        reminders = Reminder.defaults
        // Some reminders repeat on their own, so clear them, after any re-plan still running.
        let previous = nudgeTask
        nudgeTask = Task {
            await previous?.value
            NotificationManager.cancelAll()
        }
    }

    /// This week (Monday → now) and last week up to the same weekday and time.
    static func weekSoFar(now: Date = .now) -> (start: Date, lastWeekStart: Date, sameMomentLastWeek: Date, days: Int) {
        let cal = Calendar.vita
        let start = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
        let lastWeekStart = cal.date(byAdding: .day, value: -7, to: start) ?? start
        let sameMoment = cal.date(byAdding: .day, value: -7, to: now) ?? now
        let days = (cal.dateComponents([.day], from: start, to: cal.startOfDay(for: now)).day ?? 0) + 1
        return (start, lastWeekStart, sameMoment, days)
    }

    /// This week so far against last week at the same point, for the Quick log widget.
    private var weekComparison: (sleepThisWeek: [Double], sleepLastWeekAvg: Double?, walkWeekKm: Double,
                                 walkLastWeekKm: Double?, workoutLastWeekMinutes: Int?, days: Int) {
        let cal = Calendar.current
        let now = Date.now
        let week = Self.weekSoFar(now: now)
        let sameDayLastWeek = cal.startOfDay(for: week.sameMomentLastWeek)
        // Only compare once there's a last week to compare with.
        let comparable = isDemo || healthConnected || cal.startOfDay(for: activitySince) <= week.lastWeekStart

        let sleepThisWeek = sleepHistory.filter { $0.date >= week.start }.map(\.value)
        let lastNights = sleepHistory.filter { $0.date >= week.lastWeekStart && $0.date <= sameDayLastWeek && $0.value > 0 }.map(\.value)
        let sleepLastWeekAvg = comparable && !lastNights.isEmpty ? lastNights.reduce(0, +) / Double(lastNights.count) : nil

        let walkWeekKm = walkHistory.filter { $0.date >= week.start }.reduce(0) { $0 + $1.value } / 1000
        var walkLastWeekKm: Double?
        if comparable {
            // Health's time-of-day figure only compares fairly when the band counted neither week.
            if let measured = walkLastWeekByNow, !band.activityDays.contains(where: { $0 >= week.lastWeekStart }) {
                walkLastWeekKm = measured / 1000
            } else if walkHistory.contains(where: { $0.date <= week.lastWeekStart }) {
                // No time-of-day figure (demo): whole days before, plus the share of that day gone by now.
                let before = walkHistory.filter { $0.date >= week.lastWeekStart && $0.date < sameDayLastWeek }.reduce(0) { $0 + $1.value }
                let thatDay = walkHistory.first { cal.isDate($0.date, inSameDayAs: sameDayLastWeek) }?.value ?? 0
                let share = now.timeIntervalSince(cal.startOfDay(for: now)) / 86400
                walkLastWeekKm = (before + thatDay * share) / 1000
            }
        }

        let workoutLastWeek = workouts.filter { $0.date >= week.lastWeekStart && $0.date < week.sameMomentLastWeek }
            .reduce(0) { $0 + $1.minutes }
        return (sleepThisWeek, sleepLastWeekAvg, walkWeekKm, walkLastWeekKm,
                comparable ? workoutLastWeek : nil, week.days)
    }

    var widgetSnapshot: WidgetSnapshot {
        let next = suggestions.first
        let cal = Calendar.current
        let lastToday = workouts.last { cal.isDateInToday($0.date) }
        let week = weekComparison
        var snapshot = WidgetSnapshot(calories: caloriesToday, calorieGoal: plan.calories,
                              // Unused: the widgets show walkedKm / walkGoalKm.
                              steps: 0, stepGoal: 0,
                              sleepHours: lastNightSleep, sleepGoal: plan.sleepHours,
                              nextTitle: next?.title ?? "", nextDetail: next?.detail ?? "",
                              focusSleep: focusSleep, score: todayScore, weekDelta: weekDelta,
                              updatedAt: .now,
                              sleepWeek: sleepHistory.suffix(7).map(\.value),
                              sleepSource: sleepSource(for: .now),
                              weekWorkoutMinutes: weekActiveMinutes, weekWorkoutGoal: plan.weeklyActiveMinutes,
                              weightKg: profile.weightKg,
                              lastActivity: lastToday.map { $0.note ?? $0.kind.title },
                              lastActivityAt: lastToday.map { $0.date.addingTimeInterval(Double($0.minutes * 60)) },
                              mealsToday: todayMeals.count,
                              foodWeek: caloriesHistory(days: 7).map { Int($0.value) },
                              walkedKm: walkedKmToday, walkGoalKm: Double(plan.walkMeters) / 1000,
                              weekDaysSoFar: week.days, sleepThisWeek: week.sleepThisWeek,
                              sleepLastWeekAvg: week.sleepLastWeekAvg,
                              walkWeekKm: week.walkWeekKm, walkLastWeekKm: week.walkLastWeekKm,
                              workoutLastWeekMinutes: week.workoutLastWeekMinutes)
        snapshot.summary = widgetSummary
        snapshot.food = widgetFood
        snapshot.night = widgetNight
        return snapshot
    }

    private var widgetFood: WidgetSnapshot.Food {
        let focus = profile.foodFocus
        let cal = Calendar.current
        let earlier = (1...7).compactMap { cal.date(byAdding: .day, value: -$0, to: .now) }
            .map { focus.value(of: meals(on: $0)) }
            .filter { $0 > 0 }
        return .init(followsProtein: focus == .protein, protein: proteinToday, proteinGoal: plan.protein,
                     weekAverage: earlier.isEmpty ? nil : earlier.reduce(0, +) / earlier.count)
    }

    /// Last night, if there is one from the band or you corrected it by hand.
    private var widgetNight: WidgetSnapshot.Night? {
        guard bandPaired else { return nil }
        let cal = Calendar.current
        let recorded = band.night(endingOn: .now)
        let edited = sleepLog(for: .now) != nil
        let hours = edited ? sleepHours(for: .now) : recorded?.asleepHours ?? 0
        guard hours > 0 else { return nil }
        let week = (0..<7).compactMap { cal.date(byAdding: .day, value: -$0, to: .now) }
            .compactMap { band.night(endingOn: $0)?.asleepHours }
        let stretches = edited ? [] : (recorded?.stretches ?? []).map {
            WidgetSnapshot.Night.Stretch(stage: $0.stage.rawValue, minutes: $0.end.timeIntervalSince($0.start) / 60)
        }
        return .init(day: cal.startOfDay(for: .now), hours: hours, score: sleepScore(on: .now)?.total,
                     stretches: stretches, weekAverageHours: week.isEmpty ? nil : week.reduce(0, +) / Double(week.count))
    }

    /// What Home's top card says about today.
    private var widgetSummary: WidgetSnapshot.Summary {
        let recovery = recovery(on: .now)
        let activity = activity(on: .now)
        let meals = todayMeals
        let message = HomeMessage(.init(
            isToday: true,
            hour: Calendar.current.component(.hour, from: .now),
            recovery: recovery?.level, recoveryFactor: recovery?.factor,
            sleepHours: sleepSource(for: .now) == .assumed ? 0 : sleepHours(for: .now), sleepGoal: plan.sleepHours,
            steps: activity.steps, stepGoal: plan.stepGoal,
            calories: caloriesToday, calorieGoal: plan.calories,
            protein: meals.reduce(0) { $0 + $1.protein }, proteinGoal: plan.protein,
            meals: meals.count, workoutMinutes: workoutMinutes(on: .now)))
        let note: String
        if let level = recovery?.level {
            note = level.title
        } else if let recovery {
            let nights = Recovery.nightsForScore - recovery.earlierNights
            note = nights > 0 ? "In \(nights) night\(nights == 1 ? "" : "s")" : "No reading"
        } else {
            note = "No night"
        }
        return .init(bandPaired: bandPaired, nightScore: recovery?.score, nightNote: note,
                     nightLevel: recovery?.level?.rawValue, steps: activity.steps, stepGoal: plan.stepGoal,
                     good: message.good, next: message.next)
    }

    func updateWidget() {
        widgetSnapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Persistence

    private func persist() {
        let enc = JSONEncoder()
        defaults.set(try? enc.encode(profile), forKey: "profile")
        defaults.set(try? enc.encode(loggedMeals), forKey: "meals")
        defaults.set(hasOnboarded, forKey: "hasOnboarded")
        defaults.set(focusSleep, forKey: "focusSleep")
        defaults.set(healthConnected, forKey: "healthConnected")
        defaults.set(paywallShownDay, forKey: "paywallShownDay")
        defaults.set(skippedMeals, forKey: "skippedMeals")
        defaults.set(try? enc.encode(sleepLogs), forKey: "sleepLogs")
        defaults.set(sleepPromptedDay, forKey: "sleepPromptedDay")
        defaults.set(try? enc.encode(workoutLogs), forKey: "workoutLogs")
        defaults.set(activitySince, forKey: "activitySince")
        defaults.set(try? enc.encode(reminders), forKey: "reminders")
    }

    // MARK: Demo data (launch with -demo)

    private static let demoDishes: [MealType: [String]] = [
        .breakfast: ["Oatmeal with banana", "Greek yogurt with berries", "Eggs on toast"],
        .lunch: ["Chicken, rice and salad", "Pasta with tuna", "Poke bowl", "Lentil soup"],
        .dinner: ["Salmon with potatoes", "Veggie omelette", "Steak and vegetables", "Chicken curry"],
    ]

    private static let demoRoughDays: Set<Int> = [4, 11, 18, 23]

    private static let demoDays = 120

    private func seedDemo() {
        hasOnboarded = true
        sleepLogs = []
        healthConnected = true
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var rng = SeededGenerator(seed: 42)
        var demoMeals: [Meal] = []
        for offset in (1..<Self.demoDays).reversed() {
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
        loggedMeals = demoMeals
        let dayFraction = min(max(Double(now - profile.wakeMinutes) / Double(16 * 60), 0.05), 1)
        // Today runs behind on walking so the move nudge can be seen in the afternoon.
        healthDistance = (0..<Self.demoDays).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            // A few rough days so the calendar and best/worst insights have something to show,
            // and a slow wave over the weeks so Trends has a shape.
            let wave = 1 + 0.18 * sin(Double(offset) / 9)
            let full = Self.demoRoughDays.contains(offset) ? Double.random(in: 1350...2400, using: &rng) : Double.random(in: 3400...8600, using: &rng) * wave
            return DayStat(date: day, value: offset == 0 ? (full * dayFraction * 0.3).rounded() : full.rounded())
        }
        healthSleep = (0..<Self.demoDays).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let wave = 0.5 * sin(Double(offset) / 11)
            let hours = Self.demoRoughDays.contains(offset) ? Double.random(in: 4.6...5.4, using: &rng) : Double.random(in: 5.8...8.4, using: &rng) + wave
            return DayStat(date: day, value: offset == 0 ? 6.3 : hours)
        }
        workoutLogs = []
        activityPresets = [ActivityPreset(kind: .run, minutes: 40, distanceKm: 7),
                           ActivityPreset(kind: .gym, minutes: 30, name: "Gym · 3–4 exercises")]
        // Gym done today, logged from the widget: at midday once that's over, so it isn't always "just now".
        let midday = Date.todayAt(minutes: 12 * 60 + 30)
        if let gym = activityPresets.last {
            workoutLogs = [gym.workout(at: midday < .now ? midday : .now, weightKg: profile.weightKg)]
        }
        activitySince = cal.date(byAdding: .day, value: -Self.demoDays, to: today) ?? today
        let kinds: [WorkoutKind] = [.gym, .run, .racket, .cycling, .walk]
        let older = Array(stride(from: 31, to: Self.demoDays, by: 3)).filter { $0 % 4 != 0 }
        healthWorkouts = ([28, 26, 24, 21, 19, 17, 14, 12, 10, 7, 5, 3] + older).enumerated().compactMap { n, offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let minutes = [30, 45, 60][n % 3]
            let kind = kinds[n % kinds.count]
            return Workout(date: day.addingTimeInterval(18.5 * 3600), kind: kind, minutes: minutes,
                           calories: Int(kind.met * profile.weightKg * Double(minutes) / 60), fromHealth: true)
        }
        healthSteps = healthDistance.map { DayStat(date: $0.date, value: ($0.value * BandDemo.stepsPerMeter).rounded()) }
        bandHistory.lastSync = .now
        bandState = .synced
        bandBattery = BandDemo.battery
        band = BandDemo.make(sleep: Array(healthSleep.suffix(35)), walks: Array(healthDistance.suffix(35)),
                             workouts: workoutLogs + healthWorkouts, wakeMinutes: profile.wakeMinutes)
        updateNightScores()
    }
}

/// The band button's state.
enum BandState: Equatable {
    case notPaired
    /// Looking, connecting or reading (yellow).
    case syncing
    /// Read in the last 15 minutes (green).
    case synced
    /// Couldn't be reached after about 30 s of retries (red).
    case failed

    static let freshFor: TimeInterval = 15 * 60
    static let giveUpAfter: TimeInterval = 30
}

enum DataSource: String, Equatable {
    case band, health

    var label: String {
        switch self {
        case .band: "Band"
        case .health: "Apple Health"
        }
    }
}

/// One day's movement from one source. Values are nil when unknown.
struct DayActivity: Equatable {
    var date: Date
    var steps: Int?
    /// Only the band provides it, as an estimate.
    var activeCalories: Int?
    var meters: Int?
    var source: DataSource?
}

private struct NightScores {
    var sleep: Int
    var recovery: Int?
    var restingHeartRate: Double?
}

struct VoiceLogRequest: Equatable {
    let id = UUID()
    var meal: MealType?
    /// Start recording as the sheet opens.
    var record = false
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
