import XCTest

final class BandDecoderTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private lazy var today = cal.date(from: DateComponents(year: 2026, month: 12, day: 24))!

    private func bytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").map { UInt8($0, radix: 16)! } }

    private func frame(_ head: [UInt8]) -> [UInt8] {
        var f = head + [UInt8](repeating: 0, count: 15 - head.count)
        f.append(f.reduce(0, &+))
        return f
    }

    /// The sleep reply the band sent on 24 December.
    private var sleepReply: [UInt8] {
        bytes("BC 27 27 00 47 B9 01 00 24 C7 00 58 02 02 23 03 24 02 15 04 0F 02 11 03 08 02 0E 04 11 02 27 03 1B 02 18 04 16 02 1E 03 1E 02 34 02 0E")
    }

    func testNightAsTheBandSentIt() throws {
        let night = try XCTUnwrap(BandDecoder.nights(sleepReply, today: today, calendar: cal).first)
        XCTAssertEqual(night.start, today.addingTimeInterval(199 * 60))   // 03:19
        XCTAssertEqual(night.end, today.addingTimeInterval(600 * 60))     // 10:00
        XCTAssertEqual(night.stretches.count, 16)
        XCTAssertEqual(night.asleepHours, 401.0 / 60, accuracy: 0.001)
        XCTAssertEqual(night.seconds(in: .deep), 101 * 60)
        XCTAssertEqual(night.seconds(in: .rem), 54 * 60)
    }

    func testDamagedSleepReplyIsIgnored() {
        var reply = sleepReply
        reply[20] &+= 1
        XCTAssertEqual(BandDecoder.nights(reply, today: today, calendar: cal), [])
        XCTAssertEqual(BandDecoder.nights(Array(sleepReply.prefix(20)), today: today, calendar: cal), [])
    }

    func testHeartFramesBecomeFiveMinuteSamples() {
        var history = BandDecoder.HeartHistory()
        history.add(frame([0x15, 0, 3, 5]))
        history.add(frame([0x15, 1, 0x80, 0x60, 0x2C, 0x6B, 60, 0, 62]))
        XCTAssertFalse(history.isComplete)
        history.add(frame([0x15, 2, 70]))
        XCTAssertTrue(history.isComplete)
        let samples = history.samples(midnight: today, now: today.addingTimeInterval(3600))
        XCTAssertEqual(samples.map(\.bpm), [60, 62, 70])
        XCTAssertEqual(samples.map { $0.date.timeIntervalSince(today) }, [0, 600, 2700])
        XCTAssertEqual(history.samples(midnight: today, now: today.addingTimeInterval(900)).count, 2)
    }

    /// A day of steps as published for a related device (colmi_r02_client).
    func testStepFrames() {
        var history = BandDecoder.StepHistory()
        history.add(frame([0x43, 0xF0, 0x02, 0x01]))
        XCTAssertFalse(history.isComplete)
        history.add(frame([0x43, 0x23, 0x08, 0x13, 0x10, 0x00, 0x02, 0xC8, 0x00, 0x30, 0x00, 0x1B, 0x00]))
        XCTAssertFalse(history.isComplete)
        history.add(frame([0x43, 0x23, 0x08, 0x13, 0x14, 0x01, 0x02, 0xB6, 0x18, 0xAA, 0x04, 0x69, 0x03]))
        XCTAssertTrue(history.isComplete)
        let slots = history.activity(midnight: today, now: today.addingTimeInterval(86_400))
        XCTAssertEqual(slots.map(\.steps), [48, 1194])
        XCTAssertEqual(slots.map(\.meters), [27, 873])
        XCTAssertEqual(slots.map { $0.date.timeIntervalSince(today) }, [4 * 3600, 5 * 3600])
        XCTAssertEqual(slots[0].kcal, 2, accuracy: 0.001)
        let day = BandActivityDay(slots: slots)
        XCTAssertEqual(day.steps, 1242)
        XCTAssertEqual(day.activeCalories, 65)
    }

    func testNoStepsAndOddCalories() {
        var history = BandDecoder.StepHistory()
        history.add(frame([0x43, 0xFF]))
        XCTAssertTrue(history.isComplete)
        XCTAssertTrue(history.activity(midnight: today, now: today).isEmpty)
        // Calories far from what the steps could burn are left unknown.
        XCTAssertNil(BandActivityDay(slots: [BandActivity(date: today, steps: 100, kcal: 900, meters: 70)]).activeCalories)
    }

    func testBatteryReply() {
        XCTAssertEqual(BandDecoder.battery(frame([0x03, 64, 0])), BandBattery(percent: 64, charging: false))
        XCTAssertEqual(BandDecoder.battery(frame([0x03, 15, 1])), BandBattery(percent: 15, charging: true))
        XCTAssertNil(BandDecoder.battery(frame([0x03, 200, 0])))
        XCTAssertNil(BandDecoder.battery(frame([0x15, 64, 0])))
    }

    func testSameReadingTwiceCountsOnce() {
        var history = BandHistory()
        let sample = HeartSample(date: today, bpm: 60)
        history.merge(heart: [sample], nights: [], at: today, calendar: cal)
        history.merge(hrv: [], stress: [], at: today)
        history.merge(activity: [], at: today)
        history.merge(heart: [sample], nights: [], at: today.addingTimeInterval(60), calendar: cal)
        XCTAssertEqual(history.heart, [sample])
        XCTAssertEqual(history.daysToRead(now: today.addingTimeInterval(86_400), calendar: cal), 2)
        XCTAssertEqual(BandHistory().daysToRead(now: today, calendar: cal), 7)
    }
}
