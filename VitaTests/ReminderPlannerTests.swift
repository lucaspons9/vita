import XCTest

final class ReminderPlannerTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Monday 28 December 2026.
    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func context(meals: Set<MealType> = [], walked: Int? = nil, lastWorkout: Int = 28,
                         weighedAt: Date? = nil) -> ReminderContext {
        ReminderContext(now: date(28), calendar: cal, mealsToday: meals, weighedAt: weighedAt,
                        lastWorkout: date(lastWorkout, 8), walkedMeters: walked, walkGoalMeters: 6000)
    }

    private func days(_ planned: [PlannedNotification]) -> [Int] { planned.compactMap(\.components.day) }

    func testDefaultsOnlyPlanTheFoodReminderAtTen() {
        let planned = ReminderPlanner.plan(Reminder.defaults, context())
        XCTAssertEqual(Set(planned.map(\.type)), [.logFood])
        XCTAssertEqual(planned.first?.components.hour, 22)
        XCTAssertEqual(days(planned).first, 28)
    }

    func testLoggedDinnerDropsOnlyToday() {
        let planned = ReminderPlanner.plan([.make(.logFood)], context(meals: [.dinner]))
        XCTAssertEqual(days(planned).first, 29)
        XCTAssertEqual(planned.count, ReminderPlanner.daysAhead - 1)
    }

    func testAlwaysRepeats() {
        var r = Reminder.make(.logFood)
        r.onlyIfMissing = false
        XCTAssertEqual(ReminderPlanner.plan([r], context(meals: [.dinner])).map(\.repeats), [true])
        r.weekdays = [2, 4]
        XCTAssertEqual(ReminderPlanner.plan([r], context()).compactMap(\.components.weekday), [2, 4])
    }

    func testMealFollowsTheTime() {
        var r = Reminder.make(.logFood)
        r.minutes = 15 * 60
        XCTAssertEqual(r.meal, .lunch)
        r.minutes = 10 * 60
        XCTAssertEqual(r.meal, .breakfast)
    }

    func testWalkingNeedsHealthAndSkipsTodayWhenOnTrack() {
        XCTAssertTrue(ReminderPlanner.plan([.make(.walking)], context()).isEmpty)
        XCTAssertEqual(days(ReminderPlanner.plan([.make(.walking)], context(walked: 1000))).first, 28)
        XCTAssertEqual(days(ReminderPlanner.plan([.make(.walking)], context(walked: 4000))).first, 29)
    }

    func testNoWorkoutStartsThreeDaysAfterTheLast() {
        XCTAssertEqual(days(ReminderPlanner.plan([.make(.noWorkout)], context(lastWorkout: 28))).first, 31)
    }

    func testWeighInSkipsTheWeekAlreadyDone() {
        // Weighed this Monday: next Monday (4 January) is the first.
        var r = Reminder.make(.logWeight)
        r.minutes = 20 * 60
        XCTAssertEqual(days(ReminderPlanner.plan([r], context(weighedAt: date(28, 8)))).first, 4)
    }

    func testStaysUnderTheSystemLimit() {
        let all = ReminderType.allCases.map { Reminder.make($0) }
        let planned = ReminderPlanner.plan(all, context(walked: 0, lastWorkout: 20))
        XCTAssertEqual(planned.count, ReminderPlanner.limit)
    }
}
