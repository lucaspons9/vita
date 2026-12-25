import XCTest

final class BandDataTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private lazy var today = cal.date(from: DateComponents(year: 2026, month: 12, day: 25))!

    private func at(_ hours: Double, daysAgo: Int = 0) -> Date {
        cal.date(byAdding: .day, value: -daysAgo, to: today)!.addingTimeInterval(hours * 3600)
    }

    /// 11 PM to 7 AM with an hour awake in the middle.
    private func night(_ daysAgo: Int) -> BandNight {
        BandNight(stretches: [
            .init(stage: .light, start: at(-1, daysAgo: daysAgo), end: at(3, daysAgo: daysAgo)),
            .init(stage: .awake, start: at(3, daysAgo: daysAgo), end: at(4, daysAgo: daysAgo)),
            .init(stage: .deep, start: at(4, daysAgo: daysAgo), end: at(7, daysAgo: daysAgo)),
        ])!
    }

    private func samples(from start: Date, hours: Double, bpm: Double) -> [HeartSample] {
        (0..<Int(hours * 12)).map { HeartSample(date: start.addingTimeInterval(Double($0) * 300), bpm: bpm) }
    }

    func testAsleepLeavesOutAwakeTime() {
        XCTAssertEqual(night(0).asleepHours, 7, accuracy: 0.001)
        XCTAssertNil(BandNight(stretches: []))
    }

    func testRestingIsTheLowestHalfHourAsleep() throws {
        let heart = samples(from: at(-1), hours: 3, bpm: 60) + samples(from: at(2), hours: 1, bpm: 50)
            + samples(from: at(3), hours: 4, bpm: 58) + samples(from: at(8), hours: 1, bpm: 40) // awake: doesn't count
        let band = BandData(heart: heart, nights: [night(0)], calendar: cal)
        XCTAssertEqual(try XCTUnwrap(band.restingHeartRate(on: at(12))), 50, accuracy: 0.001)
    }

    func testUsualNeedsFourteenEarlierNights() {
        func band(_ count: Int) -> BandData {
            let days = 0...count
            return BandData(heart: days.flatMap { samples(from: at(-1, daysAgo: $0), hours: 8, bpm: $0 == 0 ? 70 : 53) },
                            nights: days.map(night), calendar: cal)
        }
        XCTAssertNil(band(13).usualResting(before: today))
        XCTAssertEqual(band(13).nightsUntilUsual(before: today), 1)
        // Today's own night doesn't move its comparison.
        XCTAssertEqual(band(14).usualResting(before: today), 52...54)
        XCTAssertEqual(band(14).usualSleepHours(before: today)!, 7, accuracy: 0.001)
    }

    func testHeartDayWindowsAndGaps() throws {
        XCTAssertNil(HeartDay(band: BandData(calendar: cal), day: today, now: at(17), calendar: cal))
        let heart = samples(from: at(-1), hours: 8, bpm: 55) + samples(from: at(10), hours: 2, bpm: 75)
        let band = BandData(heart: heart, nights: [night(0)], calendar: cal)

        let live = try XCTUnwrap(HeartDay(band: band, day: today, now: at(17), calendar: cal))
        XCTAssertEqual(live.start, at(-7))
        XCTAssertEqual(live.runs.count, 2) // nothing recorded between 7 and 10
        XCTAssertEqual(live.latest.bpm, 75)
        XCTAssertNotNil(live.night)

        let past = try XCTUnwrap(HeartDay(band: band, day: today, now: at(40), calendar: cal))
        XCTAssertFalse(past.isToday)
        XCTAssertEqual(past.end, at(20))
    }
}
