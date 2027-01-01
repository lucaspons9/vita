import XCTest

final class WalkDetectorTests: XCTestCase {
    private let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).addingTimeInterval(12 * 3600)

    private func minutes(_ meters: [Double]) -> [(start: Date, meters: Double)] {
        meters.enumerated().map { (start: start.addingTimeInterval(Double($0.offset) * 60), meters: $0.element) }
    }

    private func walks(_ meters: [Double]) -> [DetectedWalk] {
        WalkDetector.walks(minutes: minutes(meters), now: start.addingTimeInterval(6 * 3600))
    }

    private func repeated(_ value: Double, _ count: Int) -> [Double] { Array(repeating: value, count: count) }

    func testSteadyWalkWithShortPauseIsOneStretch() {
        let found = walks(repeated(80, 15) + repeated(0, 3) + repeated(80, 15))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.minutes, 33)
        XCTAssertEqual(found.first?.meters, 2400)
        XCTAssertEqual(found.first?.looksLike, .walk)
    }

    func testLongStopSplitsAndShortPartsAreDropped() {
        XCTAssertTrue(walks(repeated(80, 15) + repeated(0, 4) + repeated(80, 15)).isEmpty)
    }

    func testPotteringAboutIsNotAWalk() {
        XCTAssertTrue(walks(repeated(20, 60)).isEmpty)
        // One moving minute in four: the pauses are short, but the average is far too slow.
        XCTAssertTrue(walks(Array(repeating: [50.0, 0, 0, 0], count: 10).flatMap { $0 }).isEmpty)
    }

    func testFastPaceIsARun() {
        XCTAssertEqual(walks(repeated(160, 25)).first?.looksLike, .run)
    }

    func testRunIsFoundBetweenWarmUpAndCoolDown() {
        let samples = minutes(repeated(80, 10) + repeated(160, 12) + repeated(80, 10))
        let found = WalkDetector.found(minutes: samples, now: start.addingTimeInterval(6 * 3600))
        XCTAssertEqual(found.map(\.minutes), [12])
        XCTAssertEqual(found.first?.looksLike, .run)
    }

    func testBandStepsAndHeartMakeARun() {
        let slots = [2400, 1400, 600].enumerated().map {
            BandActivity(date: start.addingTimeInterval(Double($0.offset) * 900), steps: $0.element, kcal: 0, meters: $0.element)
        }
        let heart = [HeartSample(date: start.addingTimeInterval(1000), bpm: 150)]
        let now = start.addingTimeInterval(6 * 3600)
        let found = WalkDetector.bandRuns(slots: slots, heart: heart, now: now)
        XCTAssertEqual(found.map(\.minutes), [30])
        XCTAssertEqual(found.first?.looksLike, .run)
        XCTAssertEqual(WalkDetector.bandRuns(slots: slots, heart: [], now: now).map(\.minutes), [15])
    }

    func testBandDaysIgnoreTheIPhone() {
        let now = start.addingTimeInterval(6 * 3600)
        let phone = walks(repeated(80, 30))
        let slots = [1300, 1300].enumerated().map {
            BandActivity(date: start.addingTimeInterval(3600 + Double($0.offset) * 900), steps: $0.element, kcal: 0, meters: 900)
        }
        let found = WalkDetector.combined(slots: slots, heart: [], phone: phone, now: now)
        XCTAssertEqual(found.map(\.minutes), [30])
        XCTAssertEqual(found.first?.interval.start, slots[0].date)
        XCTAssertEqual(WalkDetector.combined(slots: [], heart: [], phone: phone, now: now), phone)
    }

    func testStretchStillGoingIsNotOfferedYet() {
        let samples = minutes(repeated(80, 30))
        XCTAssertTrue(WalkDetector.walks(minutes: samples, now: start.addingTimeInterval(32 * 60)).isEmpty)
    }

    func testAnsweredOrLoggedWalksAreNotSuggested() {
        let found = walks(repeated(80, 30))
        XCTAssertEqual(WalkDetector.suggestion(from: found, answered: [], logged: []), found.first)
        XCTAssertNil(WalkDetector.suggestion(from: found, answered: [found[0].interval], logged: []))
        let byHand = Workout(date: start.addingTimeInterval(5 * 3600), kind: .walk, minutes: 30, calories: 100)
        XCTAssertNil(WalkDetector.suggestion(from: found, answered: [], logged: [byHand]))
        let gym = Workout(date: start.addingTimeInterval(5 * 3600), kind: .gym, minutes: 30, calories: 100)
        XCTAssertNotNil(WalkDetector.suggestion(from: found, answered: [], logged: [gym]))
    }
}
