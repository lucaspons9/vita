import Foundation

/// Turns the band's replies into samples and nights. Layouts as read on an H59MAX (firmware 1.00.16).
enum BandDecoder {
    /// Heart rate history of one day: a header frame with the frame count, then numbered frames of 5-minute values.
    struct HeartHistory {
        private(set) var isComplete = false
        private var frameCount: Int?
        private var frames: [Int: [UInt8]] = [:]

        /// Takes one 16-byte reply to command 0x15; anything else is ignored.
        mutating func add(_ frame: [UInt8]) {
            guard frame.count == 16, frame.dropLast().reduce(0, &+) == frame[15] else { return }
            // Error bit set, or "no data".
            if frame[0] == 0x95 || (frame[0] == 0x15 && frame[1] == 0xFF) { isComplete = true; return }
            guard frame[0] == 0x15 else { return }
            if frame[1] == 0 {
                frameCount = Int(frame[2])
            } else {
                // The first data frame starts with the day's timestamp.
                frames[Int(frame[1])] = Array(frame[(frame[1] == 1 ? 6 : 2)..<15])
            }
            if let frameCount, frames.count >= frameCount - 1 { isComplete = true }
        }

        /// Readings of the day starting at `midnight`, without empty slots or anything after `now`.
        func samples(midnight: Date, now: Date) -> [HeartSample] {
            var slot = 0
            var out: [HeartSample] = []
            for index in frames.keys.sorted() {
                // A missing frame leaves a hole instead of shifting what follows.
                slot = index == 1 ? 0 : 9 + (index - 2) * 13
                for value in frames[index] ?? [] {
                    let date = midnight.addingTimeInterval(Double(slot) * 300)
                    if value > 0, date <= now { out.append(HeartSample(date: date, bpm: Double(value))) }
                    slot += 1
                }
            }
            return out
        }
    }

    /// Stress (command 0x37) or HRV (0x39) history of one day, in 30-minute slots.
    struct SlotHistory {
        let command: UInt8
        private(set) var isComplete = false
        private var frameCount: Int?
        private var frames: [Int: [UInt8]] = [:]

        init(command: UInt8) { self.command = command }

        mutating func add(_ frame: [UInt8]) {
            guard frame.count == 16, frame.dropLast().reduce(0, &+) == frame[15] else { return }
            if frame[0] == command | 0x80 || (frame[0] == command && frame[1] == 0xFF) { isComplete = true; return }
            guard frame[0] == command else { return }
            if frame[1] == 0 {
                frameCount = Int(frame[2])
            } else {
                // The first data frame starts with a day byte.
                frames[Int(frame[1])] = Array(frame[(frame[1] == 1 ? 3 : 2)..<15])
            }
            if let frameCount, frames.count >= frameCount - 1 { isComplete = true }
        }

        func readings(midnight: Date, now: Date) -> [BandReading] {
            frames.keys.sorted().flatMap { index in
                let first = index == 1 ? 0 : 12 + (index - 2) * 13
                return (frames[index] ?? []).enumerated().compactMap { offset, value in
                    let date = midnight.addingTimeInterval(Double(first + offset) * 1800)
                    return value > 0 && date <= now ? BandReading(date: date, value: Double(value)) : nil
                }
            }
        }
    }

    /// Steps, calories and distance of one day (command 0x43), one reply per 15-minute slot that has data.
    /// The layout comes from community reverse-engineering (colmi_r02_client, for related devices) and is not yet
    /// verified on this band, so anything out of range is dropped.
    ///
    /// Reply: `43 year month day slot index count . . calories(2) steps(2) meters(2) . checksum`, numbers low byte first.
    /// An optional header `43 F0 count flag` comes first; flag 1 means calories are in tens.
    struct StepHistory {
        private(set) var isComplete = false
        private var calorieFactor = 1
        private var slots: [Int: (steps: Int, kcal: Double, meters: Int)] = [:]

        mutating func add(_ frame: [UInt8]) {
            guard frame.count == 16, frame.dropLast().reduce(0, &+) == frame[15] else { return }
            // Error bit set, or "no data".
            if frame[0] == 0xC3 || (frame[0] == 0x43 && frame[1] == 0xFF) { isComplete = true; return }
            guard frame[0] == 0x43 else { return }
            if frame[1] == 0xF0 {
                calorieFactor = frame[3] == 1 ? 10 : 1
                return
            }
            if Int(frame[5]) >= Int(frame[6]) - 1 { isComplete = true }
            let slot = Int(frame[4])
            guard slot < 96 else { return }
            func number(_ at: Int) -> Int { Int(frame[at]) | Int(frame[at + 1]) << 8 }
            let steps = number(9), meters = number(11)
            // Nobody takes 5,000 steps in 15 minutes.
            guard steps <= 5000, meters <= 10_000 else { return }
            // Calories look to be counted in small calories: a thousand to a kcal.
            slots[slot] = (steps, Double(number(7) * calorieFactor) / 1000, meters)
        }

        func activity(midnight: Date, now: Date) -> [BandActivity] {
            slots.keys.sorted().compactMap { slot in
                let date = midnight.addingTimeInterval(Double(slot) * 900)
                guard date <= now, let value = slots[slot] else { return nil }
                return BandActivity(date: date, steps: value.steps, kcal: value.kcal, meters: value.meters)
            }
        }
    }

    /// The reply to command 0x03: `03 percent charging`. Unverified, like the steps.
    static func battery(_ frame: [UInt8]) -> BandBattery? {
        guard frame.count == 16, frame.dropLast().reduce(0, &+) == frame[15],
              frame[0] == 0x03, frame[1] <= 100 else { return nil }
        let charging: Bool? = frame[2] == 0 ? false : frame[2] == 1 ? true : nil
        return BandBattery(percent: Int(frame[1]), charging: charging)
    }

    /// The length of a whole bulk message (`BC type length crc body`), once its header has arrived.
    static func bulkLength(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 6, bytes[0] == 0xBC else { return nil }
        return 6 + Int(bytes[2]) + Int(bytes[3]) << 8
    }

    static func crc16(_ bytes: [UInt8]) -> UInt16 {
        bytes.reduce(0xFFFF) { crc, byte in
            (0..<8).reduce(crc ^ UInt16(byte)) { c, _ in c & 1 == 1 ? (c >> 1) ^ 0xA001 : c >> 1 }
        }
    }

    /// Every stored night in the reply to command 0x27. The body is a night count, then for each night:
    /// days ago, length, start and end (minutes after midnight) and (stage, minutes) pairs.
    static func nights(_ message: [UInt8], today: Date, calendar: Calendar = .current) -> [BandNight] {
        guard let length = bulkLength(message), message.count >= length, message[1] == 0x27, length > 7 else { return [] }
        let body = Array(message[6..<length])
        guard crc16(body) == UInt16(message[4]) | UInt16(message[5]) << 8 else { return [] }

        var out: [BandNight] = []
        var at = 1
        for _ in 0..<Int(body[0]) {
            guard at + 2 <= body.count else { break }
            let daysAgo = Int(body[at]), size = Int(body[at + 1])
            let first = at + 2
            at = first + size
            guard size >= 6, at <= body.count,
                  let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: today)) else { break }
            let endMinutes = Int(body[first + 2]) | Int(body[first + 3]) << 8
            let pairs = stride(from: first + 4, to: at - 1, by: 2).map { (code: body[$0], minutes: Int(body[$0 + 1])) }
            // Counted back from wake-up, so a night that began before midnight needs no special case.
            let total = pairs.reduce(0) { $0 + $1.minutes }
            var start = day.addingTimeInterval(Double(endMinutes - total) * 60)
            let stretches = pairs.map { pair in
                let end = start.addingTimeInterval(Double(pair.minutes) * 60)
                defer { start = end }
                return BandNight.Stretch(stage: stage(pair.code), start: start, end: end)
            }
            if let night = BandNight(stretches: stretches) { out.append(night) }
        }
        return out
    }

    /// 2, 3 and 4 match the band's own app; any other code is taken as awake.
    private static func stage(_ code: UInt8) -> SleepStage {
        switch code {
        case 2: .light
        case 3: .deep
        case 4: .rem
        default: .awake
        }
    }
}
