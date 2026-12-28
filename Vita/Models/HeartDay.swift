import Foundation

/// What Home's top card shows for one day: the last 24 hours for today, 8 PM to 8 PM for a past day, so the night is
/// always whole. Nil when the band has no heart rate for it.
struct HeartDay {
    let isToday: Bool
    let start: Date
    let end: Date
    /// 15-minute averages, split wherever the band recorded nothing for a while.
    let runs: [[HeartSample]]
    let latest: HeartSample
    let night: BandNight?
    let resting: Int?
    let usualResting: ClosedRange<Int>?
    let nightsUntilUsual: Int

    init?(band: BandData, day: Date, now: Date = .now, calendar: Calendar = .current) {
        isToday = calendar.isDate(day, inSameDayAs: now)
        end = isToday ? now : calendar.startOfDay(for: day).addingTimeInterval(20 * 3600)
        start = end.addingTimeInterval(-24 * 3600)
        let samples = band.heart(from: start, to: end)
        guard let latest = samples.last else { return nil }
        self.latest = latest
        // Half-hour averages: calm enough to read, and a workout still shows.
        runs = Self.runs(Self.averaged(samples, from: start, every: 30 * 60), maxGap: 60 * 60)
        // Copies: a closure can't reach `self` before every property is set.
        let window = (start: start, end: end)
        night = band.night(endingOn: day).flatMap { $0.end <= window.end && $0.end > window.start ? $0 : nil }
        resting = band.restingHeartRate(on: day).map { Int($0.rounded()) }
        usualResting = band.usualResting(before: day)
        nightsUntilUsual = band.nightsUntilUsual(before: day)
    }

    /// The highest point of the line between two moments.
    func peak(from: Date, to: Date) -> HeartSample? {
        runs.joined().filter { $0.date >= from && $0.date <= to }.max { $0.bpm < $1.bpm }
    }

    static func averaged(_ samples: [HeartSample], from start: Date, every step: TimeInterval = 15 * 60) -> [HeartSample] {
        Dictionary(grouping: samples) { Int($0.date.timeIntervalSince(start) / step) }
            .map { _, group in
                let count = Double(group.count)
                let offset = group.reduce(0) { $0 + $1.date.timeIntervalSince(start) } / count
                return HeartSample(date: start.addingTimeInterval(offset), bpm: group.reduce(0) { $0 + $1.bpm } / count)
            }
            .sorted { $0.date < $1.date }
    }

    static func runs(_ samples: [HeartSample], maxGap: TimeInterval = 45 * 60) -> [[HeartSample]] {
        samples.reduce(into: []) { runs, sample in
            if let last = runs.last?.last, sample.date.timeIntervalSince(last.date) <= maxGap {
                runs[runs.count - 1].append(sample)
            } else {
                runs.append([sample])
            }
        }
    }
}
