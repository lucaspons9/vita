import XCTest

final class PlanRecoveryTests: XCTestCase {
    func testStepGoalComesFromTheWalkingGoal() {
        var p = UserProfile()
        p.activity = .low
        p.goal = .maintain
        p.priority = .balanced
        let plan = Plan.make(for: p, focusSleep: false)
        XCTAssertEqual(plan.walkMeters, 5000)
        XCTAssertEqual(plan.stepGoal, 7000)
    }

    func testOwnGoalsWinAndMacrosFollowCalories() {
        var p = UserProfile()
        let usual = Plan.make(for: p, focusSleep: false)
        p.calorieGoal = usual.calories * 2
        p.stepGoal = 14_000
        p.sleepGoal = 7.5
        p.weeklyActiveGoal = 300
        let own = Plan.make(for: p, focusSleep: false)
        XCTAssertEqual(own.calories, usual.calories * 2)
        XCTAssertEqual(Double(own.protein), Double(usual.protein) * 2, accuracy: 3)
        XCTAssertEqual(Double(own.fat), Double(usual.fat) * 2, accuracy: 3)
        XCTAssertGreaterThan(own.carbs, usual.carbs)
        XCTAssertEqual(own.stepGoal, 14_000)
        XCTAssertEqual(own.walkMeters, 10_000)
        XCTAssertEqual(own.sleepHours, 7.5)
        XCTAssertEqual(own.weeklyActiveMinutes, 300)
        XCTAssertEqual(Plan.recommended(for: p), usual)
    }

    func testProfileSavedBeforeGoalsStillLoads() throws {
        let data = try JSONEncoder().encode(UserProfile())
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("calorieGoal"))
        XCTAssertNil(try JSONDecoder().decode(UserProfile.self, from: data).calorieGoal)
    }

    func testRecoveryWords() {
        XCTAssertEqual([54, 55, 64, 65, 79, 80].map { Recovery.Level(score: $0) }, [.low, .fair, .fair, .good, .good, .great])
    }

    func testSleepScoreParts() throws {
        let start = Date(timeIntervalSince1970: 0)
        func at(_ hours: Double) -> Date { start.addingTimeInterval(hours * 3600) }
        // 8 h in bed, all asleep: 1.5 h deep, 1.75 h REM.
        let night = try XCTUnwrap(BandNight(stretches: [
            .init(stage: .light, start: at(0), end: at(4.75)),
            .init(stage: .deep, start: at(4.75), end: at(6.25)),
            .init(stage: .rem, start: at(6.25), end: at(8)),
        ]))
        let score = SleepScore(night: night, goal: 8, bedtimes: [700, 710])
        XCTAssertEqual(score.parts.map(\.kind), SleepScore.Part.Kind.allCases)
        XCTAssertEqual(score.total, 100)
    }
}
