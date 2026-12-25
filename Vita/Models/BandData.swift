import Foundation

struct HeartSample: Equatable {
    var date: Date
    var bpm: Double
}

/// In the order the night chart shows them, top to bottom.
enum SleepStage: Int, CaseIterable, Identifiable {
    case awake, rem, light, deep

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .awake: "Awake"
        case .rem: "REM"
        case .light: "Light"
        case .deep: "Deep"
        }
    }
}

/// One night as the band recorded it: back-to-back stretches, oldest first.
struct BandNight: Equatable {
    struct Stretch: Equatable {
        var stage: SleepStage
        var start: Date
        var end: Date
    }

    let stretches: [Stretch]
    let start: Date
    let end: Date

    init?(stretches: [Stretch]) {
        let sorted = stretches.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        guard let first = sorted.first, let last = sorted.last else { return nil }
        self.stretches = sorted
        start = first.start
        end = last.end
    }

    func seconds(in stage: SleepStage) -> TimeInterval {
        stretches.filter { $0.stage == stage }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }

    /// Time asleep, without the awake stretches.
    var asleepHours: Double {
        SleepStage.allCases.filter { $0 != .awake }.reduce(0) { $0 + seconds(in: $1) } / 3600
    }
}

/// What the band measured. Empty until band sync exists (BAND_SPEC.md, phase 1); `-demo` fills it with sample data.
struct BandData {
    /// Nights needed before "usually" is shown.
    static let nightsForUsual = 14
    private static let usualWindow = 28

    /// Oldest first.
    let heart: [HeartSample]
    /// Keyed by the start of the day you woke up on.
    private let nights: [Date: BandNight]
    /// Resting heart rate per night, same keys.
    private let resting: [Date: Double]
    private let calendar: Calendar

    init(heart: [HeartSample] = [], nights: [BandNight] = [], calendar: Calendar = .current) {
        let heart = heart.sorted { $0.date < $1.date }
        let byDay = Dictionary(nights.map { (calendar.startOfDay(for: $0.end), $0) }, uniquingKeysWith: { $1 })
        self.heart = heart
        self.nights = byDay
        self.calendar = calendar
        resting = byDay.compactMapValues { night in
            Self.lowestHalfHour(Self.slice(heart, from: night.start, to: night.end))
        }
    }

    /// The night that ended on the morning of `day`.
    func night(endingOn day: Date) -> BandNight? { nights[calendar.startOfDay(for: day)] }

    func restingHeartRate(on day: Date) -> Double? { resting[calendar.startOfDay(for: day)] }

    func heart(from start: Date, to end: Date) -> [HeartSample] { Array(Self.slice(heart, from: start, to: end)) }

    /// Your resting range (mean ± 1 sd) over the nights before `day`, or nil while there are too few.
    func usualResting(before day: Date) -> ClosedRange<Int>? {
        let values = earlier(resting, before: day)
        guard values.count >= Self.nightsForUsual else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        let spread = max(variance.squareRoot(), 1)
        return Int((mean - spread).rounded())...Int((mean + spread).rounded())
    }

    /// Nights still missing before `usualResting` is known.
    func nightsUntilUsual(before day: Date) -> Int {
        max(Self.nightsForUsual - earlier(resting, before: day).count, 0)
    }

    /// Average hours asleep over the nights before `day`, or nil while there are too few.
    func usualSleepHours(before day: Date) -> Double? {
        let values = earlier(nights, before: day).map(\.asleepHours)
        guard values.count >= Self.nightsForUsual else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func earlier<Value>(_ byDay: [Date: Value], before day: Date) -> [Value] {
        let end = calendar.startOfDay(for: day)
        guard let start = calendar.date(byAdding: .day, value: -Self.usualWindow, to: end) else { return [] }
        return byDay.filter { $0.key >= start && $0.key < end }.map(\.value)
    }

    private static func slice(_ samples: [HeartSample], from start: Date, to end: Date) -> ArraySlice<HeartSample> {
        let lower = firstIndex(in: samples) { $0.date >= start }
        let upper = firstIndex(in: samples) { $0.date > end }
        return samples[lower..<max(lower, upper)]
    }

    /// Binary search: `matches` is false up to some point and true from there on.
    private static func firstIndex(in samples: [HeartSample], where matches: (HeartSample) -> Bool) -> Int {
        var low = 0, high = samples.count
        while low < high {
            let mid = (low + high) / 2
            if matches(samples[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }

    /// The lowest average over any 30 minutes with at least three readings.
    private static func lowestHalfHour(_ samples: ArraySlice<HeartSample>) -> Double? {
        var lowest: Double?
        for i in samples.indices {
            let limit = samples[i].date.addingTimeInterval(30 * 60)
            guard let last = samples.last, last.date >= limit.addingTimeInterval(-5 * 60) else { break }
            let window = samples[i...].prefix { $0.date < limit }
            guard window.count >= 3 else { continue }
            let average = window.reduce(0) { $0 + $1.bpm } / Double(window.count)
            lowest = min(lowest ?? average, average)
        }
        return lowest
    }
}
