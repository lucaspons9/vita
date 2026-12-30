import XCTest

// Numbers are formatted for the device's region ("3.7 km" or "3,7 km"), so expected text uses the same formatters.
final class InsightsTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()
    /// Wednesday 14 October 2026, midday.
    private lazy var today = cal.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 12))!
    private let goals = InsightGoals(sleepHours: 8, walkMeters: 6000, calories: 2000, protein: 120, weeklyWorkoutMinutes: 150)

    private func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: today))! }

    private func summary(_ offset: Int, score: Int? = 70, sleep: Double = 0, workout: Int = 0, kcal: Int = 0,
                         protein: Int = 0, meals: Int = 0, walk: Int = 2250, weakest: VitaScore.Part? = nil) -> DaySummary {
        let s = score.map { total -> VitaScore in
            switch weakest {
            case .sleep: VitaScore(sleep: 40, activity: 90, food: 85, total: total)
            case .activity: VitaScore(sleep: 90, activity: 30, food: 85, total: total)
            case .food: VitaScore(sleep: 90, activity: 85, food: 30, total: total)
            case nil: VitaScore(sleep: 95, activity: 90, food: 85, total: total)
            }
        }
        return DaySummary(date: day(offset), score: s, sleepHours: sleep, walkMeters: walk, workoutMinutes: workout,
                          calories: kcal, protein: protein, mealCount: meals)
    }

    func testSleepStatsCountsLastNightAndDebt() {
        let days = [summary(0, sleep: 7), summary(1, sleep: 8), summary(2, sleep: 6.5), summary(3, sleep: 7.9)]
            + (7..<14).map { summary($0, sleep: 7.5) }
        let s = Insights.sleep(days, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(s.nights, 4)
        XCTAssertEqual(s.nightsOnGoal, 2) // 8h and 7h 54m (within 15 min)
        XCTAssertEqual(s.debtHours, 1 + 1.5 + 0.1, accuracy: 0.001)
        XCTAssertEqual(s.previousAverage!, 7.5, accuracy: 0.001)
    }

    func testWalkStatsLeaveOutToday() {
        let days = [summary(0, walk: 400), summary(1, walk: 6800), summary(2, walk: 5800), summary(3, walk: 3000)]
        let s = Insights.walking(days, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(s.days, 3)
        XCTAssertEqual(s.average, 5200)
        XCTAssertEqual(s.daysOnGoal, 2) // 6800 and 5800 m (≥ 95% of 6000)
        XCTAssertEqual(s.best?.walkMeters, 6800)
    }

    func testFoodStatsJudgeCaloriesOnlyOnCompleteDays() {
        let days = [summary(1, kcal: 2100, protein: 130, meals: 3), summary(2, kcal: 2600, protein: 90, meals: 3),
                    summary(3, kcal: 500, protein: 20, meals: 1), summary(0, kcal: 2000, meals: 3)]
        let f = Insights.food(days, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(f.loggedDays, 3)
        XCTAssertEqual(f.completeDays, 2)
        XCTAssertEqual(f.onTargetDays, 1) // 2600 is 30% over, not "on goal"
        XCTAssertEqual(f.averageCalories, 2350)
        XCTAssertEqual(f.proteinDays, 1)
    }

    func testFocusPicksSleepWhenNightsAreShort() {
        let days = (0..<7).map { summary($0, sleep: $0 < 2 ? 8 : 6.5, kcal: 2000, meals: 3, walk: 6800) }
        let f = Insights.focus(days, goals: goals, today: today, calendar: cal)!
        XCTAssertEqual(f.pillar, .sleep)
        XCTAssertEqual(f.detail, "2 of 7 nights reached 8h, 7h 30m short this week. Going to bed 60 min earlier would close most of it.")
    }

    func testFocusPicksWalking() {
        let days = (0..<8).map { summary($0, sleep: 8, workout: 30, kcal: 2000, meals: 3, walk: 3700) }
        let f = Insights.focus(days, goals: goals, today: today, calendar: cal)!
        XCTAssertEqual(f.pillar, .walking)
        XCTAssertEqual(f.detail, "0 of 7 days reached 6 km, averaging \(formatKm(3.7)). A 30 min walk a day closes the gap.")
    }

    func testFocusOnTrack() {
        let days = (0..<8).map { summary($0, sleep: 8, workout: 30, kcal: 2000, meals: 3, walk: 6800) }
        XCTAssertNil(Insights.focus(days, goals: goals, today: today, calendar: cal)!.pillar)
    }

    func testFocusAsksToLogFoodWhenItsTheGap() {
        let days = (0..<8).map { summary($0, sleep: 8, workout: 30, walk: 6800) }
        let f = Insights.focus(days, goals: goals, today: today, calendar: cal)!
        XCTAssertEqual(f.pillar, .food)
        XCTAssertEqual(f.title, "Log your meals")
    }

    func testFocusSuggestsWorkoutsOnlyWhenTheRestIsOnTrack() {
        let days = (0..<8).map { summary($0, sleep: 8, workout: $0 == 2 ? 45 : 0, kcal: 2000, meals: 3, walk: 6800) }
        let f = Insights.focus(days, goals: goals, today: today, calendar: cal)!
        XCTAssertEqual(f.pillar, .workouts)
        XCTAssertEqual(f.detail, "45 min of 2h 30m in the last 7 days. 3 sessions of ~35 min would get you there.")
    }

    func testFocusNeedsData() {
        XCTAssertNil(Insights.focus([summary(1, sleep: 7)], goals: goals, today: today, calendar: cal))
    }

    func testSleepPatterns() {
        let rested = (1...4).map { summary($0, sleep: 8, kcal: 2000, meals: 3, walk: 6800) }
        let short = (5...8).map { summary($0, sleep: 6, kcal: 2300, meals: 3, walk: 4500) }
        let lines = Insights.sleepPatterns(rested + short, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(lines, ["After nights of 7h 30m+, you walk \(formatKm(2.3)) more (\(formatKm(6.8)) vs \(formatKm(4.5))).",
                               "After short nights you eat 300 kcal more than after good ones."])
    }

    func testSleepPatternsNeedEnoughNights() {
        let days = [summary(1, sleep: 8, walk: 6800), summary(2, sleep: 6, walk: 3700)]
        XCTAssertTrue(Insights.sleepPatterns(days, goals: goals, today: today, calendar: cal).isEmpty)
    }

    func testFoodStreakSkipsUnloggedToday() {
        let days = [summary(0, meals: 0), summary(1, meals: 2), summary(2, meals: 1), summary(3, meals: 0), summary(4, meals: 3)]
        XCTAssertEqual(Insights.foodStreak(days, today: today, calendar: cal), 2)
    }

    func testFoodStreakIncludesToday() {
        let days = (0..<5).map { summary($0, meals: 1) }
        XCTAssertEqual(Insights.foodStreak(days, today: today, calendar: cal), 5)
    }

    func testWorkoutWeeksStreak() {
        // Weeks start Monday: this week is 0–2 days ago, last week 3–9, the one before 10–16.
        let days = [summary(1, workout: 30),
                    summary(5, workout: 90), summary(7, workout: 60),
                    summary(10, workout: 160),
                    summary(20, workout: 20)]
        let w = Insights.workoutWeeks(days, goal: 150, today: today, calendar: cal)
        XCTAssertEqual(w.thisWeekMinutes, 30)
        XCTAssertEqual(w.lastWeekMinutes, 150)
        XCTAssertEqual(w.streak, 2)
    }

    func testBestAndWorstThisMonth() {
        let days = [summary(1, score: 90), summary(2, score: 55, sleep: 5.5, weakest: .sleep), summary(3, score: 72),
                    summary(0, score: 20), summary(20, score: 10)]
        let bw = Insights.bestAndWorst(days, goals: goals, today: today, calendar: cal)!
        XCTAssertEqual(bw.best.day.date, day(1))
        XCTAssertEqual(bw.best.reason, "Sleep, activity and food all on track")
        XCTAssertEqual(bw.worst.day.date, day(2))
        XCTAssertEqual(bw.worst.reason, "Short sleep: 5h 30m")
    }

    func testBestAndWorstNeedsTwoDays() {
        XCTAssertNil(Insights.bestAndWorst([summary(1, score: 90)], goals: goals, today: today, calendar: cal))
    }

    func testWorstReasonFood() {
        let d = summary(1, score: 50, kcal: 2700, weakest: .food)
        XCTAssertEqual(Insights.worstReason(d, goals: goals), "Food off plan: \(2700.formatted()) kcal, 700 over")
    }

    func testTopFoods() {
        func meal(_ offset: Int, _ names: [String]) -> Meal {
            Meal(date: day(offset), type: .lunch, title: "", transcript: "",
                 items: names.map { FoodItem(name: $0, calories: 100, protein: 5, carbs: 10, fat: 2) }, healthScore: 7)
        }
        let meals = [meal(1, ["Coffee", "Toast"]), meal(2, ["coffee", "Eggs"]), meal(3, ["Coffee ", "Eggs"]),
                     meal(4, ["Toast"]), meal(40, ["Pizza", "Pizza", "Pizza"])]
        let top = Insights.topFoods(meals, today: today, calendar: cal)
        XCTAssertEqual(top.map(\.name), ["Coffee", "Toast", "Eggs"])
        XCTAssertEqual(top.map(\.count), [3, 2, 2])
    }

    func testMovementUsesSteps() {
        var goals = self.goals
        goals.steps = 8000
        // Far enough by distance, short on steps: steps decide.
        let days = (0..<8).map { offset in
            var d = summary(offset, sleep: 8, kcal: 2000, meals: 3, walk: 6800)
            d.steps = 5000
            return d
        }
        XCTAssertEqual(Insights.marks(days[1], goals: goals, today: today, calendar: cal).move, .missed)
        XCTAssertEqual(Insights.steps(days, goals: goals, today: today, calendar: cal).daysOnGoal, 0)
        let focus = Insights.focus(days, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(focus?.pillar, .walking)
        XCTAssertEqual(focus?.detail, "0 of 7 days reached \(8000.formatted()) steps, averaging \(5000.formatted()). A 30 min walk a day closes the gap.")
    }

    func testPatterns() {
        func days(_ offsets: ClosedRange<Int>, sleep: Double, steps: Int) -> [DaySummary] {
            offsets.map { offset in
                var d = summary(offset, sleep: sleep)
                d.steps = steps
                return d
            }
        }
        let all = days(1...3, sleep: 8, steps: 9000) + days(4...6, sleep: 6, steps: 6000)
        let found = Insights.patterns(all, goals: goals, today: today, calendar: cal)
        XCTAssertTrue(found.isEmpty, "three days a side isn't enough")
        let more = days(1...4, sleep: 8, steps: 9000) + days(5...8, sleep: 6, steps: 6000)
        let sleep = Insights.patterns(more, goals: goals, today: today, calendar: cal).first { $0.cause == .goodSleep }
        XCTAssertEqual(sleep?.effect, .steps)
        XCTAssertEqual(sleep?.with, 9000)
        XCTAssertEqual(sleep?.without, 6000)
        XCTAssertTrue(Insights.patterns(days(1...2, sleep: 8, steps: 9000), goals: goals, today: today, calendar: cal).isEmpty)
    }

    func testDailyMessagesAreReadFromTheReply() {
        let found = Insights.messages(from: "**Sleep is short** | 1 of 7 nights.\n- Walk more | 5,000 steps.\nC | c\nD | d")
        XCTAssertEqual(found.map(\.title), ["Sleep is short", "Walk more", "C"])
        XCTAssertEqual(found.first?.text, "1 of 7 nights.")
        XCTAssertEqual(Insights.messages(from: "All steady.").map(\.text), ["All steady."])
        XCTAssertTrue(Insights.messages(from: "  ").isEmpty)
    }

    func testDayMarks() {
        // Finished day: sleep 7h50 counts (within 15 min), walking short but a workout, food within 10%.
        let good = Insights.marks(summary(1, sleep: 7.8, workout: 30, kcal: 2150, meals: 3), goals: goals, today: today, calendar: cal)
        XCTAssertEqual(good, .init(sleep: .met, move: .met, food: .met))
        // Short night, little walking, one meal only: food has nothing to judge.
        let bad = Insights.marks(summary(2, sleep: 6, kcal: 900, meals: 1), goals: goals, today: today, calendar: cal)
        XCTAssertEqual(bad, .init(sleep: .missed, move: .missed, food: .noData))
        // Today stays open for move and food, unless food is already over.
        let now = Insights.marks(summary(0, sleep: 8, kcal: 1200, meals: 2), goals: goals, today: today, calendar: cal)
        XCTAssertEqual(now, .init(sleep: .met, move: .pending, food: .pending))
        let over = Insights.marks(summary(0, kcal: 2500, meals: 3, walk: 6800), goals: goals, today: today, calendar: cal)
        XCTAssertEqual(over, .init(sleep: .noData, move: .met, food: .missed))
    }

    func testWeekTallyStartsMonday() {
        // Today is Wednesday: Monday (2 days ago) and Tuesday count, last Sunday doesn't.
        let days = [summary(3, sleep: 8, workout: 60, kcal: 2000, meals: 3),
                    summary(2, sleep: 8, kcal: 2000, meals: 3, walk: 6800),
                    summary(1, sleep: 6, workout: 30, kcal: 3000, meals: 3),
                    summary(0, sleep: 7, walk: 1500)]
        let w = Insights.week(days, containing: today, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(w.sleep, .init(met: 1, of: 3))
        XCTAssertEqual(w.move, .init(met: 2, of: 2))
        XCTAssertEqual(w.food, .init(met: 1, of: 2))
        XCTAssertEqual(w.workoutMinutes, 30)
        XCTAssertEqual(w.sleepAverage ?? 0, 7, accuracy: 0.01)
    }

    func testWeeklyPeriods() {
        // Today is Wednesday 14 Oct: this week is Mon 12 – today, last week Mon 5 – Sun 11.
        let days = [summary(9, sleep: 8, workout: 60, kcal: 2000, meals: 3, walk: 6800),   // Mon 5
                    summary(4, sleep: 6, workout: 30, kcal: 2600, meals: 3, walk: 3000),    // Sat 10
                    summary(2, sleep: 7, kcal: 1950, meals: 2, walk: 6000),                 // Mon 12
                    summary(0, sleep: 8, workout: 45, kcal: 500, meals: 1, walk: 750)]      // today
        let p = Insights.periods(days, unit: .week, count: 2, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(p.count, 2)
        XCTAssertEqual(p[0].start, day(9))
        XCTAssertFalse(p[0].isCurrent)
        XCTAssertEqual(p[0].sleepAverage ?? 0, 7, accuracy: 0.01)
        XCTAssertEqual(p[0].nightsOnGoal, 1)
        XCTAssertEqual(p[0].workoutMinutesPerWeek, 90)
        XCTAssertEqual(p[0].foodDays, 2)
        XCTAssertEqual(p[0].foodDaysOnTarget, 1)
        XCTAssertTrue(p[1].isCurrent)
        // Today's walking and food don't count yet; last night does.
        XCTAssertEqual(p[1].walkMetersAverage ?? 0, 6000, accuracy: 0.1)
        XCTAssertEqual(p[1].nights, 2)
        XCTAssertEqual(p[1].foodDays, 1)
        XCTAssertEqual(p[1].workoutMinutes, 45)
        XCTAssertEqual(Insights.usual(p, { $0.sleepAverage }) ?? 0, 7, accuracy: 0.01)
    }

    func testMonthlyWorkoutsScaleToAWeek() {
        let days = [summary(20, workout: 310)] // 24 September
        let p = Insights.periods(days, unit: .month, count: 2, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(p[0].workoutMinutes, 310)
        XCTAssertEqual(p[0].workoutMinutesPerWeek, 72) // 310 / 30 days * 7
    }
}
