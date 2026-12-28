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

    func testSameReadingTwiceCountsOnce() {
        var history = BandHistory()
        let sample = HeartSample(date: today, bpm: 60)
        history.merge(heart: [sample], nights: [], at: today, calendar: cal)
        history.merge(heart: [sample], nights: [], at: today.addingTimeInterval(60), calendar: cal)
        XCTAssertEqual(history.heart, [sample])
        XCTAssertEqual(history.daysToRead(now: today.addingTimeInterval(86_400), calendar: cal), 2)
        XCTAssertEqual(BandHistory().daysToRead(now: today, calendar: cal), 7)
    }
}
