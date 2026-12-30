import Foundation

struct HeartSample: Equatable, Codable {
    var date: Date
    var bpm: Double
}

/// A stress (0–100) or HRV (ms) value the band stored.
struct BandReading: Equatable, Codable {
    var date: Date
    var value: Double
}

/// Steps the band counted in one 15-minute slot. Decoded from community notes (command 0x43), not yet verified.
struct BandActivity: Equatable, Codable {
    /// Start of the slot.
    var date: Date
    var steps: Int
    var kcal: Double
    var meters: Int
}

/// A day of the band's step slots added up.
struct BandActivityDay: Equatable {
    var steps: Int
    /// Nil when the band's figure is missing or makes no sense next to its steps.
    var activeCalories: Int?
    var meters: Int?

    init(slots: [BandActivity]) {
        steps = slots.reduce(0) { $0 + $1.steps }
        let distance = slots.reduce(0) { $0 + $1.meters }
        meters = distance > 0 ? distance : nil
        // The unit of the calorie field is unverified: walking is roughly 0.04 kcal a step, so anything far from
        // that means we read it wrong, and showing nothing beats showing a wrong number.
        let kcal = slots.reduce(0) { $0 + $1.kcal }
        activeCalories = steps > 0 && (0.01...0.2).contains(kcal / Double(steps)) ? Int(kcal.rounded()) : nil
    }
}

/// The band's battery as it last reported it (command 0x03, unverified).
struct BandBattery: Equatable, Codable {
    static let lowPercent = 20
    var percent: Int
    /// Nil when the reply doesn't say.
    var charging: Bool?

    var isLow: Bool { percent < Self.lowPercent }
}

/// In the order the night chart shows them, top to bottom.
enum SleepStage: Int, CaseIterable, Identifiable, Codable {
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
struct BandNight: Equatable, Codable {
    struct Stretch: Equatable, Codable {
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

/// Everything read from the band so far, kept on the phone because the band only holds about a week.
struct BandHistory: Codable, Equatable {
    var heart: [HeartSample] = []
    var nights: [BandNight] = []
    var lastSync: Date?
    // Optional, so a history saved before they were read still loads.
    var hrv: [BandReading]?
    var stress: [BandReading]?
    var activity: [BandActivity]?
    var battery: BandBattery?

    /// The same slot read twice counts once, the newer reading winning.
    mutating func merge(activity new: [BandActivity], at now: Date) {
        let oldest = now.addingTimeInterval(-Double(BandHistory.daysKept) * 86_400)
        activity = Dictionary(((activity ?? []) + new).map { ($0.date, $0) }, uniquingKeysWith: { $1 })
            .values.filter { $0.date >= oldest }.sorted { $0.date < $1.date }
    }

    mutating func merge(hrv newHRV: [BandReading], stress newStress: [BandReading], at now: Date) {
        let oldest = now.addingTimeInterval(-Double(BandHistory.daysKept) * 86_400)
        func merged(_ old: [BandReading]?, _ new: [BandReading]) -> [BandReading] {
            Dictionary(((old ?? []) + new).map { ($0.date, $0) }, uniquingKeysWith: { $1 })
                .values.filter { $0.date >= oldest }.sorted { $0.date < $1.date }
        }
        hrv = merged(hrv, newHRV)
        stress = merged(stress, newStress)
    }

    /// Adds a sync's readings. The same moment or night read twice counts once, the newer reading winning.
    mutating func merge(heart new: [HeartSample], nights newNights: [BandNight], at now: Date, calendar: Calendar = .current) {
        let oldest = calendar.date(byAdding: .day, value: -BandHistory.daysKept, to: now) ?? .distantPast
        let byDate = Dictionary((heart + new).map { ($0.date, $0) }, uniquingKeysWith: { $1 })
        heart = byDate.values.filter { $0.date >= oldest }.sorted { $0.date < $1.date }
        let byDay = Dictionary((nights + newNights).map { (calendar.startOfDay(for: $0.end), $0) }, uniquingKeysWith: { $1 })
        nights = byDay.values.filter { $0.end >= oldest }.sorted { $0.start < $1.start }
        lastSync = now
    }

    /// Days to ask the band for: since the last sync, or all it holds the first time.
    func daysToRead(now: Date, calendar: Calendar = .current) -> Int {
        guard let lastSync, hrv != nil, activity != nil else { return 7 }
        let since = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastSync), to: calendar.startOfDay(for: now)).day ?? 6
        return min(max(since + 1, 1), 7)
    }

    static let daysKept = 45

    private static var file: URL { URL.applicationSupportDirectory.appending(path: "band.json") }

    static func load() -> BandHistory {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(BandHistory.self, from: $0) } ?? BandHistory()
    }

    func save() {
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func erase() { try? FileManager.default.removeItem(at: file) }
}

/// What the band measured, ready to draw. Filled by band sync; `-demo` fills it with sample data.
struct BandData {
    /// Nights needed before "usually" is shown.
    static let nightsForUsual = 14
    private static let usualWindow = 28

    /// Oldest first.
    let heart: [HeartSample]
    let hrv: [BandReading]
    let stress: [BandReading]
    /// Keyed by the start of the day you woke up on.
    private let nights: [Date: BandNight]
    /// Resting heart rate per night, same keys.
    private let resting: [Date: Double]
    /// Step slots, keyed by start of day.
    private let slots: [Date: [BandActivity]]
    private let calendar: Calendar

    init(heart: [HeartSample] = [], nights: [BandNight] = [], hrv: [BandReading] = [], stress: [BandReading] = [],
         activity: [BandActivity] = [], calendar: Calendar = .current) {
        slots = Dictionary(grouping: activity.sorted { $0.date < $1.date }) { calendar.startOfDay(for: $0.date) }
        self.hrv = hrv
        self.stress = stress
        let heart = heart.sorted { $0.date < $1.date }
        let byDay = Dictionary(nights.map { (calendar.startOfDay(for: $0.end), $0) }, uniquingKeysWith: { $1 })
        self.heart = heart
        self.nights = byDay
        self.calendar = calendar
        resting = byDay.compactMapValues { night in
            Self.lowestHalfHour(Self.slice(heart, from: night.start, to: night.end))
        }
    }

    /// Days the band counted steps on, oldest first.
    var activityDays: [Date] { slots.keys.sorted() }

    /// Nil when the band has no step data for `day`.
    func activity(on day: Date) -> BandActivityDay? {
        slots[calendar.startOfDay(for: day)].map { BandActivityDay(slots: $0) }
    }

    /// The 15-minute slots of `day`, oldest first.
    func activitySlots(on day: Date) -> [BandActivity] { slots[calendar.startOfDay(for: day)] ?? [] }

    /// Wake-up days with a recorded night, oldest first.
    var recordedNights: [Date] { nights.keys.sorted() }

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

    /// Wake-up days with a night, before `day`, within the usual window.
    func nightDays(before day: Date) -> [Date] {
        let end = calendar.startOfDay(for: day)
        guard let start = calendar.date(byAdding: .day, value: -Self.usualWindow, to: end) else { return [] }
        return nights.keys.filter { $0 >= start && $0 < end }.sorted()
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
