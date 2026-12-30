import Foundation

/// Everything Stats needs to know about one day.
struct DaySummary: Equatable {
    var date: Date
    /// nil when nothing was recorded that day.
    var score: VitaScore?
    var sleepHours: Double = 0
    /// Walking + running distance, in meters.
    var walkMeters: Int = 0
    /// 0 when unknown.
    var steps: Int = 0
    var workoutMinutes: Int = 0
    var calories: Int = 0
    var protein: Int = 0
    var mealCount: Int = 0
    /// Calories burned, as estimated by the band.
    var activeCalories: Int?
    /// From the band's night that ended on this morning.
    var sleepScore: Int?
    var recovery: Int?
    var restingHeartRate: Double?
}

struct InsightGoals: Equatable {
    var sleepHours: Double
    /// Daily walking goal, in meters.
    var walkMeters: Int
    /// Daily step goal; 0 judges movement by distance.
    var steps: Int = 0
    var calories: Int
    var protein: Int
    var weeklyWorkoutMinutes: Int
}

extension Calendar {
    /// The app's calendar: weeks run Monday to Sunday, so the weekend closes the week.
    static var vita: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2
        return cal
    }
}

/// Plain-language insights over the user's history. Pure functions, so they're easy to test.
enum Insights {
    // MARK: Day marks

    enum Mark: Equatable {
        case met, missed
        /// Nothing recorded.
        case noData
        /// Today, still open.
        case pending
    }

    /// How a day went for sleep, movement and food, without a score.
    struct DayMarks: Equatable {
        var sleep: Mark
        var move: Mark
        var food: Mark
    }

    /// Sleep: within 15 min of the goal. Move: the step goal (95%) or any workout.
    /// Food: within 10% of the calorie goal, on days with at least two meals; today stays open unless already over.
    static func marks(_ d: DaySummary, goals: InsightGoals, today: Date, calendar cal: Calendar = .vita) -> DayMarks {
        let isToday = cal.isDate(d.date, inSameDayAs: today)
        let sleep: Mark = d.sleepHours <= 0 ? .noData : d.sleepHours >= goals.sleepHours - 0.25 ? .met : .missed
        let moved = d.workoutMinutes > 0 || reachedMovement(d, goals: goals)
        let move: Mark = moved ? .met : isToday ? .pending : d.walkMeters > 0 || d.steps > 0 ? .missed : .noData
        let goal = Double(goals.calories)
        let food: Mark
        if isToday {
            food = goal > 0 && Double(d.calories) > goal * 1.1 ? .missed : .pending
        } else if d.mealCount < 2 || goal <= 0 {
            food = .noData
        } else {
            food = abs(Double(d.calories) - goal) <= goal * 0.1 ? .met : .missed
        }
        return DayMarks(sleep: sleep, move: move, food: food)
    }

    /// Within 5% of the step goal; by distance for a day without a step count.
    static func reachedMovement(_ d: DaySummary, goals: InsightGoals) -> Bool {
        if goals.steps > 0, d.steps > 0 { return Double(d.steps) >= Double(goals.steps) * 0.95 }
        return goals.walkMeters > 0 && Double(d.walkMeters) >= Double(goals.walkMeters) * 0.95
    }

    struct Tally: Equatable {
        var met = 0
        /// Days that count: everything except today while it's still open.
        var of = 0
    }

    struct WeekTally: Equatable {
        var sleep = Tally()
        var move = Tally()
        var food = Tally()
        var workoutMinutes = 0
        var sleepAverage: Double?
    }

    /// The Monday–Sunday week containing `date`, up to today.
    static func week(_ days: [DaySummary], containing date: Date, goals: InsightGoals, today: Date,
                     calendar cal: Calendar = .vita) -> WeekTally {
        guard let interval = cal.dateInterval(of: .weekOfYear, for: date) else { return WeekTally() }
        let end = cal.startOfDay(for: today)
        let week = days.filter { $0.date >= interval.start && $0.date < interval.end && cal.startOfDay(for: $0.date) <= end }
        var out = WeekTally()
        func count(_ mark: Mark, into t: inout Tally) {
            if mark == .met { t.met += 1 }
            if mark != .pending { t.of += 1 }
        }
        for d in week {
            let m = marks(d, goals: goals, today: today, calendar: cal)
            count(m.sleep, into: &out.sleep)
            count(m.move, into: &out.move)
            count(m.food, into: &out.food)
            out.workoutMinutes += d.workoutMinutes
        }
        let nights = week.map(\.sleepHours).filter { $0 > 0 }
        out.sleepAverage = nights.isEmpty ? nil : nights.reduce(0, +) / Double(nights.count)
        return out
    }

    // MARK: Periods (Trends)

    enum PeriodUnit: Hashable { case week, month }

    /// One week (Monday–Sunday) or one calendar month, up to today.
    struct Period: Equatable {
        var start: Date
        var isCurrent: Bool
        /// Nights with sleep recorded, and their average.
        var sleepAverage: Double?
        var nights = 0
        var nightsOnGoal = 0
        /// Finished days with walking recorded, and their average distance in meters.
        var walkMetersAverage: Double?
        var walkDays = 0
        var walkDaysOnGoal = 0
        /// Average steps over finished days with a step count.
        var stepsAverage: Double?
        /// Workout minutes per week (a month is scaled to a 7-day week).
        var workoutMinutesPerWeek = 0
        var workoutMinutes = 0
        /// Finished days with at least two meals, and their average calories.
        var caloriesAverage: Double?
        var foodDays = 0
        var foodDaysOnTarget = 0
    }

    /// The last `count` weeks or months, oldest first; the current one is included and marked.
    static func periods(_ days: [DaySummary], unit: PeriodUnit, count: Int, goals: InsightGoals, today: Date,
                        calendar cal: Calendar = .vita) -> [Period] {
        let component: Calendar.Component = unit == .week ? .weekOfYear : .month
        let todayStart = cal.startOfDay(for: today)
        guard let current = cal.dateInterval(of: component, for: today) else { return [] }
        return (0..<count).reversed().compactMap { back -> Period? in
            guard let start = cal.date(byAdding: component, value: -back, to: current.start),
                  let interval = cal.dateInterval(of: component, for: start) else { return nil }
            let inPeriod = days.filter { $0.date >= interval.start && $0.date < interval.end && cal.startOfDay(for: $0.date) <= todayStart }
            let finished = inPeriod.filter { cal.startOfDay(for: $0.date) < todayStart }
            var p = Period(start: interval.start, isCurrent: back == 0)

            let nights = inPeriod.map(\.sleepHours).filter { $0 > 0 }
            p.nights = nights.count
            p.nightsOnGoal = nights.filter { $0 >= goals.sleepHours - 0.25 }.count
            p.sleepAverage = nights.isEmpty ? nil : nights.reduce(0, +) / Double(nights.count)

            let walks = finished.map(\.walkMeters).filter { $0 > 0 }
            p.walkDays = walks.count
            p.walkDaysOnGoal = finished.filter { $0.walkMeters > 0 && reachedMovement($0, goals: goals) }.count
            p.walkMetersAverage = walks.isEmpty ? nil : Double(walks.reduce(0, +)) / Double(walks.count)
            p.stepsAverage = mean(finished.filter { $0.steps > 0 }.map { Double($0.steps) })

            p.workoutMinutes = inPeriod.reduce(0) { $0 + $1.workoutMinutes }
            let length = unit == .week ? 7.0 : Double(cal.range(of: .day, in: .month, for: interval.start)?.count ?? 30)
            p.workoutMinutesPerWeek = unit == .week ? p.workoutMinutes : Int((Double(p.workoutMinutes) / length * 7).rounded())

            let eaten = finished.filter { $0.mealCount >= 2 }
            p.foodDays = eaten.count
            let goal = Double(goals.calories)
            p.foodDaysOnTarget = eaten.filter { goal > 0 && abs(Double($0.calories) - goal) <= goal * 0.1 }.count
            p.caloriesAverage = eaten.isEmpty ? nil : Double(eaten.reduce(0) { $0 + $1.calories }) / Double(eaten.count)
            return p
        }
    }

    /// Mean of the earlier periods that have a value: "your usual".
    static func usual(_ periods: [Period], _ value: (Period) -> Double?) -> Double? {
        let past = periods.filter { !$0.isCurrent }.compactMap(value)
        return past.isEmpty ? nil : past.reduce(0, +) / Double(past.count)
    }

    // MARK: Windows

    /// Days whose offset from today (0 = today, 1 = yesterday…) falls in `from...to`.
    static func window(_ days: [DaySummary], _ from: Int, _ to: Int, today: Date, calendar cal: Calendar = .current) -> [DaySummary] {
        let start = cal.startOfDay(for: today)
        return days.filter {
            let offset = cal.dateComponents([.day], from: cal.startOfDay(for: $0.date), to: start).day ?? -1
            return offset >= from && offset <= to
        }
    }

    private static func mean(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count) }

    // MARK: Sleep

    struct SleepStats: Equatable {
        /// Nights with sleep recorded in the last 7 (last night included).
        var nights: Int
        var average: Double?
        var previousAverage: Double?
        /// Nights within 15 min of the goal.
        var nightsOnGoal: Int
        /// Hours short of the goal, summed over the recorded nights.
        var debtHours: Double
        var goal: Double
    }

    /// The last 7 nights (last night included) against the 7 before.
    static func sleep(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> SleepStats {
        let this = window(days, 0, 6, today: today, calendar: cal).map(\.sleepHours).filter { $0 > 0 }
        let last = window(days, 7, 13, today: today, calendar: cal).map(\.sleepHours).filter { $0 > 0 }
        return SleepStats(nights: this.count, average: mean(this), previousAverage: mean(last),
                          nightsOnGoal: this.filter { $0 >= goals.sleepHours - 0.25 }.count,
                          debtHours: this.reduce(0) { $0 + max(goals.sleepHours - $1, 0) },
                          goal: goals.sleepHours)
    }

    // MARK: Walking

    struct WalkStats: Equatable {
        /// Finished days with walking recorded in the last 7 (today isn't over, so it's left out).
        var days: Int
        /// Average distance a day, in meters.
        var average: Int?
        var previousAverage: Int?
        /// Days within 5% of the goal.
        var daysOnGoal: Int
        var best: DaySummary?
        /// Daily goal, in meters.
        var goal: Int
    }

    static func walking(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> WalkStats {
        let this = window(days, 1, 7, today: today, calendar: cal).filter { $0.walkMeters > 0 }
        let last = window(days, 8, 14, today: today, calendar: cal).filter { $0.walkMeters > 0 }
        func avg(_ ds: [DaySummary]) -> Int? { mean(ds.map { Double($0.walkMeters) }).map { Int($0.rounded()) } }
        return WalkStats(days: this.count, average: avg(this), previousAverage: avg(last),
                         daysOnGoal: this.filter { reachedMovement($0, goals: goals) }.count,
                         best: this.max { $0.walkMeters < $1.walkMeters }, goal: goals.walkMeters)
    }

    // MARK: Steps

    struct StepStats: Equatable {
        /// Finished days with a step count in the last 7.
        var days: Int
        var average: Int?
        var previousAverage: Int?
        /// Days within 5% of the goal.
        var daysOnGoal: Int
        var goal: Int
    }

    static func steps(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> StepStats {
        let this = window(days, 1, 7, today: today, calendar: cal).filter { $0.steps > 0 }
        let last = window(days, 8, 14, today: today, calendar: cal).filter { $0.steps > 0 }
        func avg(_ ds: [DaySummary]) -> Int? { mean(ds.map { Double($0.steps) }).map { Int($0.rounded()) } }
        return StepStats(days: this.count, average: avg(this), previousAverage: avg(last),
                         daysOnGoal: this.filter { reachedMovement($0, goals: goals) }.count, goal: goals.steps)
    }

    // MARK: Food

    struct FoodStats: Equatable {
        /// Finished days in the last 7 with any food logged.
        var loggedDays: Int
        /// Days with at least two meals: only these say anything about calories.
        var completeDays: Int
        /// Complete days within 10% of the calorie goal.
        var onTargetDays: Int
        var averageCalories: Int?
        /// Logged days reaching 90% of the protein goal.
        var proteinDays: Int
        var calorieGoal: Int
        var proteinGoal: Int
    }

    static func food(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> FoodStats {
        let logged = window(days, 1, 7, today: today, calendar: cal).filter { $0.mealCount > 0 }
        let complete = logged.filter { $0.mealCount >= 2 }
        let goal = Double(max(goals.calories, 1))
        return FoodStats(loggedDays: logged.count, completeDays: complete.count,
                         onTargetDays: complete.filter { abs(Double($0.calories) / goal - 1) <= 0.1 }.count,
                         averageCalories: mean(complete.map { Double($0.calories) }).map { Int(($0 / 10).rounded()) * 10 },
                         proteinDays: logged.filter { Double($0.protein) >= Double(goals.protein) * 0.9 }.count,
                         calorieGoal: goals.calories, proteinGoal: goals.protein)
    }

    // MARK: Focus

    enum Pillar: String, CaseIterable { case sleep, walking, food, workouts }

    struct Focus: Equatable {
        /// nil when everything is on track.
        var pillar: Pillar?
        var title: String
        var detail: String
    }

    /// The one area furthest from its goal over the last 7 days, with a concrete next step.
    /// Ties go to sleep, then walking: what the app cares about most. Nil without enough data.
    static func focus(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> Focus? {
        let s = sleep(days, goals: goals, today: today, calendar: cal)
        let st = walking(days, goals: goals, today: today, calendar: cal)
        let f = food(days, goals: goals, today: today, calendar: cal)
        let sc = steps(days, goals: goals, today: today, calendar: cal)
        // Steps when there are enough days of them, distance otherwise.
        let bySteps = goals.steps > 0 && sc.days >= 3
        let workoutMinutes = window(days, 0, 6, today: today, calendar: cal).reduce(0) { $0 + $1.workoutMinutes }

        // Sleep, walking and food come first; workouts ("a bit of gym") only once those are on track.
        var core: [(Pillar, Double)] = []
        if s.nights >= 3 { core.append((.sleep, Double(s.nightsOnGoal) / Double(s.nights))) }
        if bySteps {
            core.append((.walking, Double(sc.daysOnGoal) / Double(sc.days)))
        } else if st.days >= 3 {
            core.append((.walking, Double(st.daysOnGoal) / Double(st.days)))
        }
        guard !core.isEmpty || f.loggedDays >= 3 else { return nil }
        if f.loggedDays >= 3 && f.completeDays >= 2 {
            core.append((.food, Double(f.onTargetDays) / Double(f.completeDays)))
        } else {
            core.append((.food, 0.5)) // Too little logged to judge: worth a nudge, but not above a clear problem.
        }
        let order = Pillar.allCases
        let coreWorst = core.min { ($0.1, order.firstIndex(of: $0.0)!) < ($1.1, order.firstIndex(of: $1.0)!) }!
        let workoutRatio = goals.weeklyWorkoutMinutes > 0 ? min(Double(workoutMinutes) / Double(goals.weeklyWorkoutMinutes), 1) : 1
        let worst: (Pillar, Double) = coreWorst.1 < 0.7 ? coreWorst : (.workouts, workoutRatio)
        guard worst.1 < 0.7 else {
            return Focus(pillar: nil, title: "You're on track", detail: "Sleep, walking, food and workouts all close to plan this week. Keep the rhythm.")
        }

        switch worst.0 {
        case .sleep:
            let perNight = s.nights > 0 ? s.debtHours / Double(s.nights) : 0
            let earlier = max(15, min(60, Int((perNight * 60 / 15).rounded()) * 15))
            return Focus(pillar: .sleep, title: "Sleep more",
                         detail: "\(s.nightsOnGoal) of \(s.nights) nights reached \(formatHours(s.goal)), \(formatHours(s.debtHours)) short this week. Going to bed \(earlier) min earlier would close most of it.")
        case .walking where bySteps:
            let gap = max(sc.goal - (sc.average ?? 0), 0)
            // About 100 steps a minute.
            let minutes = max(10, Int((Double(gap) / 100 / 5).rounded()) * 5)
            return Focus(pillar: .walking, title: "Walk more",
                         detail: "\(sc.daysOnGoal) of \(sc.days) days reached \(sc.goal.formatted()) steps, averaging \((sc.average ?? 0).formatted()). A \(minutes) min walk a day closes the gap.")
        case .walking:
            let gap = max(st.goal - (st.average ?? 0), 0)
            // About 12 min a km.
            let minutes = max(10, Int((Double(gap) / 1000 * 12 / 5).rounded()) * 5)
            return Focus(pillar: .walking, title: "Walk more",
                         detail: "\(st.daysOnGoal) of \(st.days) days reached \(formatMeters(st.goal)), averaging \(formatMeters(st.average ?? 0)). A \(minutes) min walk a day closes the gap.")
        case .food:
            if f.loggedDays < 3 || f.completeDays < 2 {
                return Focus(pillar: .food, title: "Log your meals",
                             detail: "Food logged on \(f.loggedDays) of the last 7 days. Log every meal for a few days to see where you stand.")
            }
            let avg = f.averageCalories ?? f.calorieGoal
            let direction = avg > f.calorieGoal ? "over" : "under"
            return Focus(pillar: .food, title: "Eat closer to plan",
                         detail: "\(f.onTargetDays) of \(f.completeDays) fully logged days landed near \(f.calorieGoal.formatted()) kcal; you averaged \(avg.formatted()), \(abs(avg - f.calorieGoal).formatted()) \(direction).")
        case .workouts:
            let left = max(goals.weeklyWorkoutMinutes - workoutMinutes, 0)
            let sessions = max(1, Int((Double(left) / 45).rounded(.up)))
            let sessionText = sessions == 1 ? "One \(max(left, 20)) min session" : "\(sessions) sessions of ~\(Int((Double(left) / Double(sessions) / 5).rounded(.up)) * 5) min"
            return Focus(pillar: .workouts, title: "Move a bit more",
                         detail: "\(formatDuration(minutes: workoutMinutes)) of \(formatDuration(minutes: goals.weeklyWorkoutMinutes)) in the last 7 days. \(sessionText) would get you there.")
        }
    }

    // MARK: Patterns

    /// How a good night changes the next day, over the last 30 days. Empty until each side has 3+ days
    /// and the difference is big enough to mean something.
    static func sleepPatterns(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> [String] {
        let recent = window(days, 1, 30, today: today, calendar: cal).filter { $0.sleepHours > 0 }
        let threshold = goals.sleepHours - 0.5
        let rested = recent.filter { $0.sleepHours >= threshold }, short = recent.filter { $0.sleepHours < threshold }
        var out: [String] = []

        let rs = rested.filter { $0.walkMeters > 0 }.map { Double($0.walkMeters) }, ss = short.filter { $0.walkMeters > 0 }.map { Double($0.walkMeters) }
        if rs.count >= 3, ss.count >= 3, let a = mean(rs), let b = mean(ss), abs(a - b) >= 400 {
            let diff = (abs(a - b) / 100).rounded() * 100
            out.append("After nights of \(formatHours(threshold))+, you walk \(formatMeters(diff)) \(a > b ? "more" : "less") (\(formatMeters(a)) vs \(formatMeters(b))).")
        }
        let rc = rested.filter { $0.mealCount >= 2 }.map { Double($0.calories) }, sc = short.filter { $0.mealCount >= 2 }.map { Double($0.calories) }
        if rc.count >= 3, sc.count >= 3, let a = mean(rc), let b = mean(sc), abs(a - b) >= 100 {
            let diff = Int((abs(a - b) / 10).rounded()) * 10
            out.append("After short nights you eat \(diff.formatted()) kcal \(b > a ? "more" : "less") than after good ones.")
        }
        let rsc = rested.compactMap { $0.score.map { Double($0.total) } }, ssc = short.compactMap { $0.score.map { Double($0.total) } }
        if out.isEmpty, rsc.count >= 3, ssc.count >= 3, let a = mean(rsc), let b = mean(ssc), abs(a - b) >= 5 {
            out.append("Your Vita Score averages \(Int(a.rounded())) after good nights and \(Int(b.rounded())) after short ones.")
        }
        return out
    }

    /// Something in your days that goes with a difference in something else.
    struct Pattern: Equatable, Identifiable {
        enum Cause: String, CaseIterable { case goodSleep, workout, walked, overCalories, weekend }
        enum Effect: String, CaseIterable { case steps, calories, sleep, restingHeartRate }
        var cause: Cause
        var effect: Effect
        /// Average effect on days with the cause and on the others.
        var with: Double
        var without: Double
        var withDays: Int
        var withoutDays: Int
        /// The difference against the day-to-day spread: how much it stands out.
        var strength: Double
        var id: String { "\(cause.rawValue)-\(effect.rawValue)" }

        /// "After a workout, you sleep 40 min longer"
        var sentence: String {
            let difference = abs(with - without)
            let more = with > without
            let lead = switch cause {
            case .goodSleep: "After a good night"
            case .workout: "After a workout"
            case .walked: "After reaching your steps"
            case .overCalories: "After eating over your goal"
            case .weekend: "On weekends"
            }
            let whole = Int(difference.rounded()).formatted()
            let result = switch effect {
            case .steps: "you walk \(whole) \(more ? "more" : "fewer") steps"
            case .calories: "you eat \(whole) kcal \(more ? "more" : "less")"
            case .sleep: "you sleep \(Insights.formatHours(difference)) \(more ? "longer" : "less")"
            case .restingHeartRate: "your resting heart rate is \(max(Int(difference.rounded()), 1)) bpm \(more ? "higher" : "lower")"
            }
            return "\(lead), \(result)"
        }
    }

    /// Nights of sleep needed before patterns are looked for.
    static let patternNights = 10

    /// Every cause against every effect it can plausibly move, over the last 90 finished days, strongest first.
    /// Each side needs 4+ days, and the difference has to be both big enough to matter and clear of the noise.
    static func patterns(_ days: [DaySummary], goals: InsightGoals, today: Date, calendar cal: Calendar = .current) -> [Pattern] {
        let recent = window(days, 1, 90, today: today, calendar: cal)
        let byDay = Dictionary(days.map { (cal.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { $1 })
        // Sleep and resting heart rate are recorded on the morning after.
        func next(_ d: DaySummary) -> DaySummary? {
            cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: d.date)).flatMap { byDay[$0] }
        }
        func has(_ cause: Pattern.Cause, _ d: DaySummary) -> Bool? {
            switch cause {
            case .goodSleep: d.sleepHours > 0 ? d.sleepHours >= goals.sleepHours - 0.5 : nil
            case .workout: d.workoutMinutes > 0
            case .walked: d.steps > 0 || d.walkMeters > 0 ? reachedMovement(d, goals: goals) : nil
            case .overCalories: d.mealCount >= 2 && goals.calories > 0 ? Double(d.calories) > Double(goals.calories) * 1.1 : nil
            case .weekend: cal.isDateInWeekend(d.date)
            }
        }
        func value(_ effect: Pattern.Effect, of d: DaySummary, after cause: Pattern.Cause) -> Double? {
            // A weekend's night is the one that ends on it; every other cause comes before the night.
            let morning = cause == .weekend ? d : next(d)
            return switch effect {
            case .steps: d.steps > 0 ? Double(d.steps) : nil
            case .calories: d.mealCount >= 2 ? Double(d.calories) : nil
            case .sleep: morning.flatMap { $0.sleepHours > 0 ? $0.sleepHours : nil }
            case .restingHeartRate: morning?.restingHeartRate
            }
        }
        let pairs: [(Pattern.Cause, [Pattern.Effect])] = [
            (.goodSleep, [.steps, .calories]),
            (.workout, [.sleep, .restingHeartRate, .calories]),
            (.walked, [.sleep, .restingHeartRate]),
            (.overCalories, [.sleep, .restingHeartRate]),
            (.weekend, [.sleep, .steps, .calories]),
        ]
        var found: [Pattern] = []
        for (cause, effects) in pairs {
            for effect in effects {
                var yes: [Double] = [], no: [Double] = []
                for d in recent {
                    guard let flag = has(cause, d), let v = value(effect, of: d, after: cause) else { continue }
                    if flag { yes.append(v) } else { no.append(v) }
                }
                let smallest: Double = switch effect {
                case .steps: 800
                case .calories: 150
                case .sleep: 0.33
                case .restingHeartRate: 2
                }
                guard yes.count >= 4, no.count >= 4, let a = mean(yes), let b = mean(no), abs(a - b) >= smallest else { continue }
                let squares = yes.reduce(0) { $0 + ($1 - a) * ($1 - a) } + no.reduce(0) { $0 + ($1 - b) * ($1 - b) }
                let spread = (squares / Double(yes.count + no.count - 2)).squareRoot()
                let strength = spread > 0 ? abs(a - b) / spread : 10
                guard strength >= 0.5 else { continue }
                found.append(Pattern(cause: cause, effect: effect, with: a, without: b,
                                     withDays: yes.count, withoutDays: no.count, strength: strength))
            }
        }
        return found.sorted { ($0.strength, $1.id) > ($1.strength, $0.id) }
    }

    /// Change between two values as a short phrase, or nil when it's negligible.
    static func change(_ current: Double?, _ previous: Double?, threshold: Double, format: (Double) -> String) -> (text: String, up: Bool)? {
        guard let current, let previous, abs(current - previous) >= threshold else { return nil }
        return ("\(format(abs(current - previous))) \(current > previous ? "more" : "less") than the week before", current > previous)
    }

    // MARK: Streaks

    /// Consecutive days with food logged, ending today (or yesterday if today has nothing yet).
    static func foodStreak(_ days: [DaySummary], today: Date, calendar cal: Calendar = .current) -> Int {
        let logged = Set(days.filter { $0.mealCount > 0 }.map { cal.startOfDay(for: $0.date) })
        var day = cal.startOfDay(for: today)
        if !logged.contains(day) { day = cal.date(byAdding: .day, value: -1, to: day) ?? day }
        var streak = 0
        while logged.contains(day) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return streak
    }

    struct WorkoutWeeks: Equatable {
        /// Consecutive weeks hitting the goal; the current week only counts once it's hit.
        var streak: Int
        var thisWeekMinutes: Int
        var lastWeekMinutes: Int
        var goal: Int
    }

    static func workoutWeeks(_ days: [DaySummary], goal: Int, today: Date, since: Date? = nil, calendar cal: Calendar = .vita) -> WorkoutWeeks {
        func minutes(inWeekOf date: Date) -> Int? {
            guard let week = cal.dateInterval(of: .weekOfYear, for: date) else { return nil }
            return days.filter { $0.date >= week.start && $0.date < week.end }.reduce(0) { $0 + $1.workoutMinutes }
        }
        let thisWeek = minutes(inWeekOf: today) ?? 0
        let lastWeekDate = cal.date(byAdding: .weekOfYear, value: -1, to: today) ?? today
        let lastWeek = minutes(inWeekOf: lastWeekDate) ?? 0
        let earliest = since ?? days.map(\.date).min() ?? today

        var streak = thisWeek >= goal && goal > 0 ? 1 : 0
        var date = lastWeekDate
        while goal > 0, let week = cal.dateInterval(of: .weekOfYear, for: date), week.end > earliest,
              let m = minutes(inWeekOf: date), m >= goal {
            streak += 1
            date = cal.date(byAdding: .weekOfYear, value: -1, to: date) ?? week.start
        }
        return WorkoutWeeks(streak: streak, thisWeekMinutes: thisWeek, lastWeekMinutes: lastWeek, goal: goal)
    }

    // MARK: Best and worst day

    struct DayHighlight: Equatable {
        var day: DaySummary
        var reason: String
    }

    /// Best and worst finished day this month by Vita Score; nil until there are two scored days.
    static func bestAndWorst(_ days: [DaySummary], goals: InsightGoals, today: Date,
                             calendar cal: Calendar = .current) -> (best: DayHighlight, worst: DayHighlight)? {
        let month = days.filter {
            $0.score != nil && cal.isDate($0.date, equalTo: today, toGranularity: .month)
                && cal.startOfDay(for: $0.date) < cal.startOfDay(for: today)
        }
        guard month.count >= 2,
              let best = month.max(by: { ($0.score?.total ?? 0, $0.date) < ($1.score?.total ?? 0, $1.date) }),
              let worst = month.min(by: { ($0.score?.total ?? 0, $0.date) < ($1.score?.total ?? 0, $1.date) }),
              best.date != worst.date
        else { return nil }
        return (DayHighlight(day: best, reason: bestReason(best, goals: goals)),
                DayHighlight(day: worst, reason: worstReason(worst, goals: goals)))
    }

    static func bestReason(_ d: DaySummary, goals: InsightGoals) -> String {
        guard let score = d.score else { return "" }
        if score.weakest == nil { return "Sleep, activity and food all on track" }
        let parts = VitaScore.Part.allCases.compactMap { p in score.value(p).map { (p, $0) } }
        guard let top = parts.max(by: { $0.1 < $1.1 }) else { return "" }
        return "Strongest: \(detail(top.0, d, goals: goals))"
    }

    static func worstReason(_ d: DaySummary, goals: InsightGoals) -> String {
        guard let score = d.score else { return "" }
        let parts = VitaScore.Part.allCases.compactMap { p in score.value(p).map { (p, $0) } }
        guard let low = parts.min(by: { $0.1 < $1.1 }) else { return "" }
        if score.weakest == nil { return "Still a solid day" }
        switch low.0 {
        case .sleep: return "Short sleep: \(formatHours(d.sleepHours))"
        case .activity: return d.workoutMinutes > 0 ? "Little movement: \(movementText(d))" : "Little movement: \(movementText(d)), no workout"
        case .food:
            let diff = d.calories - goals.calories
            if abs(diff) >= 100 { return "Food off plan: \(d.calories.formatted()) kcal, \(abs(diff).formatted()) \(diff > 0 ? "over" : "under")" }
            return "Food off plan: low protein (\(d.protein) g)"
        }
    }

    private static func movementText(_ d: DaySummary) -> String {
        d.steps > 0 ? "\(d.steps.formatted()) steps" : "\(formatMeters(d.walkMeters)) walked"
    }

    private static func detail(_ part: VitaScore.Part, _ d: DaySummary, goals: InsightGoals) -> String {
        switch part {
        case .sleep: "slept \(formatHours(d.sleepHours))"
        case .activity: d.workoutMinutes > 0 ? "\(d.workoutMinutes) min workout" : movementText(d)
        case .food: "\(d.calories.formatted()) kcal, on plan"
        }
    }

    // MARK: Food

    struct FoodCount: Equatable {
        var name: String
        var count: Int
    }

    /// Most logged food items over the last `days` days, by name (case-insensitive).
    static func topFoods(_ meals: [Meal], days: Int = 30, limit: Int = 3, today: Date, calendar cal: Calendar = .current) -> [FoodCount] {
        guard let since = cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: today)) else { return [] }
        var counts: [String: (name: String, count: Int, last: Date)] = [:]
        for meal in meals where meal.date >= since {
            for item in meal.items {
                let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let key = name.lowercased()
                let current = counts[key]
                counts[key] = (current?.name ?? name, (current?.count ?? 0) + 1, max(current?.last ?? .distantPast, meal.date))
            }
        }
        return counts.values
            .sorted { ($0.count, $0.last) > ($1.count, $1.last) }
            .prefix(limit)
            .map { FoodCount(name: $0.name, count: $0.count) }
    }

    // MARK: The coach's daily messages

    struct Message: Codable, Equatable, Identifiable {
        var title: String
        var text: String
        var id: String { title + text }
    }

    /// Up to three "Title | Text" lines; a reply without any is one message.
    static func messages(from reply: String) -> [Message] {
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "*-•#"))
        let lines = reply.split(separator: "\n").compactMap { line -> Message? in
            let parts = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: trim) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            return Message(title: parts[0], text: parts[1])
        }
        if !lines.isEmpty { return Array(lines.prefix(3)) }
        let whole = reply.trimmingCharacters(in: trim)
        return whole.isEmpty ? [] : [Message(title: "Today", text: whole)]
    }

    // MARK: Formatting

    static func formatHours(_ h: Double) -> String { formatDuration(minutes: Int((h * 60).rounded())) }

    static func formatDuration(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
