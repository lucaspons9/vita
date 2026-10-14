import XCTest

final class InsightsTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()
    /// Wednesday 14 October 2026, midday.
    private lazy var today = cal.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 12))!
    private let goals = InsightGoals(sleepHours: 8, steps: 8000, calories: 2000, protein: 120, weeklyWorkoutMinutes: 150)

    private func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: today))! }

    private func summary(_ offset: Int, score: Int? = 70, sleep: Double = 0, workout: Int = 0, kcal: Int = 0,
                         protein: Int = 0, meals: Int = 0, weakest: VitaScore.Part? = nil) -> DaySummary {
        let s = score.map { total -> VitaScore in
            switch weakest {
            case .sleep: VitaScore(sleep: 40, activity: 90, food: 85, total: total)
            case .activity: VitaScore(sleep: 90, activity: 30, food: 85, total: total)
            case .food: VitaScore(sleep: 90, activity: 85, food: 30, total: total)
            case nil: VitaScore(sleep: 95, activity: 90, food: 85, total: total)
            }
        }
        return DaySummary(date: day(offset), score: s, sleepHours: sleep, steps: 3000, workoutMinutes: workout,
                          calories: kcal, protein: protein, mealCount: meals)
    }

    func testWeekComparisonSleepSentence() {
        let days = (0..<7).map { summary($0, sleep: 6 + 50 / 60) } + (7..<14).map { summary($0, sleep: 7 + 10 / 60) }
        let sleep = Insights.weekComparison(days, goals: goals, today: today, calendar: cal).first { $0.metric == .sleep }!
        XCTAssertEqual(sleep.value, "6h 50m avg")
        XCTAssertEqual(sleep.sentence, "20 min less than last week")
        XCTAssertEqual(sleep.up, false)
        XCTAssertEqual(sleep.better, false)
    }

    func testWeekComparisonExcludesTodayFromScoreAndCalories() {
        var days = (1..<7).map { summary($0, score: 80, kcal: 2000) } + (7..<14).map { summary($0, score: 70, kcal: 2400) }
        days.append(summary(0, score: 10, kcal: 300))
        let result = Insights.weekComparison(days, goals: goals, today: today, calendar: cal)
        let score = result.first { $0.metric == .score }!
        XCTAssertEqual(score.value, "80")
        XCTAssertEqual(score.sentence, "10 points higher than last week")
        XCTAssertEqual(score.better, true)
        let kcal = result.first { $0.metric == .calories }!
        XCTAssertEqual(kcal.sentence, "400 kcal less than last week")
        XCTAssertEqual(kcal.better, true)
    }

    func testWeekComparisonWorkoutTotals() {
        let days = [summary(1, workout: 45), summary(3, workout: 60), summary(9, workout: 30)]
        let w = Insights.weekComparison(days, goals: goals, today: today, calendar: cal).first { $0.metric == .workouts }!
        XCTAssertEqual(w.value, "1h 45m")
        XCTAssertEqual(w.sentence, "1h 15m more than last week")
    }

    func testWeekComparisonWithoutHistory() {
        let days = [summary(0, sleep: 7)]
        let sleep = Insights.weekComparison(days, goals: goals, today: today, calendar: cal).first { $0.metric == .sleep }!
        XCTAssertEqual(sleep.sentence, "Nothing to compare with yet")
        XCTAssertNil(sleep.up)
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
        XCTAssertEqual(Insights.worstReason(d, goals: goals), "Food off plan: 2,700 kcal, 700 over")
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

    func testProteinDays() {
        let days = [summary(0, protein: 200, meals: 1), summary(1, protein: 110, meals: 2),
                    summary(2, protein: 60, meals: 2), summary(3, protein: 0, meals: 0)]
        XCTAssertEqual(Insights.proteinDays(days, goal: 120, today: today, calendar: cal), .init(hit: 1, logged: 2))
    }
}
