import XCTest

final class InsightsTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.locale = Locale(identifier: "en_US")
        c.firstWeekday = 2
        return c
    }()
    private let goals = InsightGoals(sleepHours: 8, steps: 8000, calories: 2000, weeklyWorkoutMinutes: 150)

    private func date(_ month: Int, _ day: Int, year: Int = 2026, hour: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Wednesday 14 October 2026, midday.
    private var today: Date { date(10, 14, hour: 12) }

    private func full(_ total: Int) -> VitaScore { VitaScore(sleep: total, activity: total, food: total, total: total) }

    private func days(_ month: Int, _ range: ClosedRange<Int>, score: VitaScore? = nil, sleep: Double = 0, steps: Int = 0,
                      workout: Int = 0, kcal: Int = 0, meals: Int = 0) -> [DaySummary] {
        range.map { DaySummary(date: date(month, $0), score: score ?? full(70), sleepHours: sleep, steps: steps,
                               workoutMinutes: workout, calories: kcal, mealCount: meals) }
    }

    // MARK: Same span

    func testMidMonthComparesSameDaySpan() {
        let (current, previous) = Insights.periods(today: today, calendar: cal)
        XCTAssertEqual(current.start, date(10, 1))
        XCTAssertEqual(previous.start, date(9, 1))
        // Today isn't finished, so Oct 1–13 vs Sep 1–13.
        XCTAssertEqual(current.days, 13)
        XCTAssertEqual(previous.days, 13)
        XCTAssertEqual(current.label(calendar: cal), "Oct 1–13")
        XCTAssertEqual(previous.label(calendar: cal), "Sep 1–13")
    }

    func testFirstOfMonthComparesWholeMonths() {
        let (current, previous) = Insights.periods(today: date(11, 1, hour: 12), calendar: cal)
        XCTAssertEqual(current.start, date(10, 1))
        XCTAssertEqual(current.days, 31)
        XCTAssertEqual(previous.start, date(9, 1))
        XCTAssertEqual(previous.days, 30)
        XCTAssertEqual(current.label(calendar: cal), "October")
        XCTAssertEqual(previous.label(calendar: cal), "September")
    }

    func testSpanIsClampedToShorterPreviousMonth() {
        let (current, previous) = Insights.periods(today: date(3, 31, hour: 12), calendar: cal)
        XCTAssertEqual(current.days, 30)
        XCTAssertEqual(previous.start, date(2, 1))
        XCTAssertEqual(previous.days, 28)
    }

    func testLaterDaysOfLastMonthAreLeftOutOfTheComparison() {
        let data = days(9, 1...13, steps: 6000) + days(9, 14...30, steps: 20000) + days(10, 1...13, steps: 7000)
        let steps = Insights.monthReport(data, goals: goals, today: today, calendar: cal).metrics.first { $0.metric == .steps }!
        XCTAssertEqual(steps.current, 7000)
        XCTAssertEqual(steps.previous, 6000)
        XCTAssertEqual(steps.change, 1000)
        // The chart shows September in full.
        XCTAssertEqual(steps.history[4].value!, (13 * 6000 + 17 * 20000) / 30, accuracy: 0.5)
    }

    func testTodayIsLeftOut() {
        let data = days(9, 1...14, steps: 5000) + days(10, 1...13, steps: 5000) + days(10, 14...14, steps: 200)
        let steps = Insights.monthReport(data, goals: goals, today: today, calendar: cal).metrics.first { $0.metric == .steps }!
        XCTAssertEqual(steps.current, 5000)
    }

    // MARK: Missing months

    func testMissingMonthsAreNilInHistory() {
        let data = days(7, 1...31, steps: 5000) + days(10, 1...13, steps: 8000)
        let report = Insights.monthReport(data, goals: goals, today: today, calendar: cal)
        let steps = report.metrics.first { $0.metric == .steps }!
        XCTAssertEqual(steps.history.map(\.month), [5, 6, 7, 8, 9, 10].map { date($0, 1) })
        XCTAssertEqual(steps.history.map(\.value), [nil, nil, 5000, nil, nil, 8000])
        // Nothing in September: no delta.
        XCTAssertNil(steps.previous)
        XCTAssertNil(steps.trend)
        XCTAssertFalse(report.hasComparison)
    }

    func testNoPreviousMonthShowsWhenComparisonStarts() {
        let report = Insights.monthReport(days(10, 1...13, steps: 8000), goals: goals, today: today, calendar: cal)
        XCTAssertFalse(report.hasComparison)
        // Nov 1 still compares October with an empty September; Nov 2 compares Nov 1 with Oct 1.
        XCTAssertEqual(report.comparisonStarts, date(11, 2))
    }

    func testComparisonStartsFollowsFirstLoggedDay() {
        let report = Insights.monthReport(days(10, 10...13, steps: 8000), goals: goals, today: today, calendar: cal)
        // Nov 11 compares Nov 1–10 with Oct 1–10, the first span holding Oct 10.
        XCTAssertEqual(report.comparisonStarts, date(11, 11))
    }

    func testComparisonStartsIsNilOnceComparing() {
        let report = Insights.monthReport(days(9, 1...13, steps: 1) + days(10, 1...13, steps: 1), goals: goals,
                                          today: today, calendar: cal)
        XCTAssertTrue(report.hasComparison)
        XCTAssertNil(report.comparisonStarts)
    }

    func testMetricsWithNoDataThisMonthAreHidden() {
        let data = days(9, 1...13, sleep: 7, steps: 4000, kcal: 2000, meals: 3) + days(10, 1...13, steps: 5000)
        let report = Insights.monthReport(data, goals: goals, today: today, calendar: cal)
        XCTAssertEqual(report.metrics.map(\.metric), [.steps])
    }

    func testNoDataAtAll() {
        let report = Insights.monthReport([], goals: goals, today: today, calendar: cal)
        XCTAssertNil(report.score)
        XCTAssertTrue(report.metrics.isEmpty)
        XCTAssertNil(report.comparisonStarts)
    }

    // MARK: Delta sign

    func testDeltaUpDownSame() {
        func steps(_ before: Int, _ now: Int) -> Insights.Progress {
            let data = days(9, 1...13, steps: before) + days(10, 1...13, steps: now)
            return Insights.monthReport(data, goals: goals, today: today, calendar: cal).metrics.first { $0.metric == .steps }!
        }
        XCTAssertEqual(steps(6000, 7000).trend, .up)
        XCTAssertEqual(steps(6000, 7000).better, true)
        XCTAssertEqual(steps(7000, 6000).trend, .down)
        XCTAssertEqual(steps(7000, 6000).better, false)
        XCTAssertEqual(steps(7000, 7050).trend, .same)
        XCTAssertNil(steps(7000, 7050).better)
    }

    func testScoreDelta() {
        let data = days(9, 1...13, score: full(72)) + days(10, 1...13, score: full(78))
        let score = Insights.monthReport(data, goals: goals, today: today, calendar: cal).score!
        XCTAssertEqual(score.current, 78)
        XCTAssertEqual(score.change, 6)
        XCTAssertEqual(score.trend, .up)
        XCTAssertEqual(score.better, true)
    }

    func testMoreSleepPastTheGoalIsNotBetter() {
        let data = days(9, 1...13, sleep: 8) + days(10, 1...13, sleep: 9.5)
        let sleep = Insights.monthReport(data, goals: goals, today: today, calendar: cal).metrics.first { $0.metric == .sleep }!
        XCTAssertEqual(sleep.trend, .up)
        XCTAssertEqual(sleep.better, false)
    }

    // MARK: Values

    func testMoveIsWorkoutMinutesPerWeek() {
        var data = days(10, 1...13)
        data[0].workoutMinutes = 65
        data[5].workoutMinutes = 65
        let move = Insights.monthReport(data, goals: goals, today: today, calendar: cal).metrics.first { $0.metric == .move }!
        XCTAssertEqual(move.current, 70, accuracy: 0.01)
    }

    func testNoWorkoutsHidesMove() {
        let report = Insights.monthReport(days(10, 1...13, steps: 5000), goals: goals, today: today, calendar: cal)
        XCTAssertFalse(report.metrics.contains { $0.metric == .move })
    }

    func testFoodCountsDaysOnCalorieTarget() {
        let data = days(10, 1...5, kcal: 2100, meals: 3) + days(10, 6...8, kcal: 2600, meals: 3)
        let food = Insights.monthReport(data, goals: goals, today: today, calendar: cal).metrics.first { $0.metric == .food }!
        XCTAssertEqual(food.current, 5)
        // Charted as the share of days on target.
        XCTAssertEqual(food.history.last?.value ?? 0, 5.0 / 8, accuracy: 0.001)
    }

    // MARK: Partial days

    func testStepsOnlyDayIsNotRated() {
        let stepsOnly = VitaScore(sleep: nil, activity: 100, food: nil, total: 100)
        XCTAssertEqual(stepsOnly.partCount, 1)
        XCTAssertNil(DaySummary(date: today, score: stepsOnly, steps: 12000).ratedScore)
        XCTAssertEqual(DaySummary(date: today, score: VitaScore(sleep: 60, activity: 100, food: nil, total: 80)).ratedScore, 80)
    }

    func testStepsOnlyMonthHasNoScoreButShowsSteps() {
        let stepsOnly = VitaScore(sleep: nil, activity: 100, food: nil, total: 100)
        let report = Insights.monthReport(days(10, 1...13, score: stepsOnly, steps: 11000), goals: goals, today: today, calendar: cal)
        XCTAssertNil(report.score)
        XCTAssertEqual(report.metrics.map(\.metric), [.steps])
    }

    func testMonthScoreIgnoresPartialDays() {
        let stepsOnly = VitaScore(sleep: nil, activity: 100, food: nil, total: 100)
        let data = days(10, 1...6, score: full(60)) + days(10, 7...13, score: stepsOnly)
        XCTAssertEqual(Insights.monthReport(data, goals: goals, today: today, calendar: cal).score?.current, 60)
    }

    func testMissingPartsBlockTheBalancedClaim() {
        XCTAssertEqual(VitaScore(sleep: nil, activity: 100, food: nil, total: 100).missingParts, [.sleep, .food])
        XCTAssertEqual(VitaScore(sleep: 90, activity: 95, food: 92, total: 92).missingParts, [])
    }
}
