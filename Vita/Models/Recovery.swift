import Foundation

/// How ready your body is after a night, against your own earlier nights (BAND_SPEC.md §3). A wellness indicator,
/// not a diagnosis.
struct Recovery {
    /// Earlier nights needed before there's a score; under `BandData.nightsForUsual` it's provisional.
    static let nightsForScore = 4

    struct Reading {
        var value: Double?
        /// Your usual (mean ± 1 sd), once there are enough nights.
        var usual: ClosedRange<Double>?
    }

    var score: Int?
    var resting: Reading
    var hrv: Reading
    var stress: Reading
    /// Hours asleep.
    var sleep: Reading
    var earlierNights: Int

    /// Nil when there's no night for `day`.
    init?(band: BandData, day: Date, sleepGoal: Double, now: Date = .now, calendar: Calendar = .current) {
        guard let night = band.night(endingOn: day) else { return nil }
        let days = band.nightDays(before: day)
        earlierNights = days.count

        func lnHRV(_ night: BandNight) -> Double? {
            let values = band.hrv.filter { $0.date >= night.start && $0.date <= night.end }.map { log($0.value) }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        func stats(_ values: [Double], minimumSD: Double) -> (mean: Double, sd: Double)? {
            guard values.count >= Self.nightsForScore else { return nil }
            let mean = values.reduce(0, +) / Double(values.count)
            let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
            return (mean, max(variance.squareRoot(), minimumSD))
        }

        let restingNow = band.restingHeartRate(on: day)
        let restingStats = stats(days.compactMap { band.restingHeartRate(on: $0) }, minimumSD: 2)
        let hrvNow = lnHRV(night)
        let hrvStats = stats(days.compactMap { band.night(endingOn: $0).flatMap(lnHRV) }, minimumSD: 0.1)

        resting = Reading(value: restingNow, usual: restingStats.map { ($0.mean - $0.sd)...($0.mean + $0.sd) })
        hrv = Reading(value: hrvNow.map { exp($0) }, usual: hrvStats.map { exp($0.mean - $0.sd)...exp($0.mean + $0.sd) })

        let sleepStats = stats(days.compactMap { band.night(endingOn: $0)?.asleepHours }, minimumSD: 0.25)
        sleep = Reading(value: night.asleepHours, usual: sleepStats.map { ($0.mean - $0.sd)...($0.mean + $0.sd) })

        // Stress: the latest value today, the day's average before.
        let today = calendar.isDate(day, inSameDayAs: now)
        let ofDay = band.stress.filter { calendar.isDate($0.date, inSameDayAs: day) }
        let current = today
            ? ofDay.last.flatMap { now.timeIntervalSince($0.date) < 2 * 3600 ? $0.value : nil }
            : (ofDay.isEmpty ? nil : ofDay.reduce(0) { $0 + $1.value } / Double(ofDay.count))
        let before = band.stress.filter { $0.date < calendar.startOfDay(for: day) }.map(\.value)
        stress = Reading(value: current, usual: days.count >= Self.nightsForScore
            ? stats(before, minimumSD: 5).map { ($0.mean - $0.sd)...($0.mean + $0.sd) } : nil)

        func clamp(_ x: Double) -> Double { min(max(x, 0), 100) }
        var parts: [(score: Double, weight: Double)] = []
        if let hrvNow, let s = hrvStats { parts.append((clamp(70 + 20 * (hrvNow - s.mean) / s.sd), 0.40)) }
        if let restingNow, let s = restingStats { parts.append((clamp(70 - 20 * (restingNow - s.mean) / s.sd), 0.25)) }
        // It needs at least one heart reading besides sleep.
        if !parts.isEmpty {
            let bedtimes = (days.suffix(6).compactMap { band.night(endingOn: $0) } + [night])
                .map { Double(($0.start.minutesSinceNoon(calendar))) }
            parts.append((Self.sleepScore(night, goal: sleepGoal, bedtimes: bedtimes), 0.35))
            let weight = parts.reduce(0) { $0 + $1.weight }
            score = Int((parts.reduce(0) { $0 + $1.score * $1.weight } / weight).rounded())
        }
    }

    static func sleepScore(_ night: BandNight, goal: Double, bedtimes: [Double]) -> Double {
        let asleep = night.asleepHours
        let inBed = night.end.timeIntervalSince(night.start) / 3600
        let duration = min(asleep / max(goal, 1), 1) * 50
        let efficiency = min(max((asleep / max(inBed, 0.1) - 0.7) / 0.2, 0), 1) * 20
        func share(_ stage: SleepStage, _ range: ClosedRange<Double>) -> Double {
            let percent = night.seconds(in: stage) / 36 / max(asleep, 0.1)
            let outside = max(range.lowerBound - percent, percent - range.upperBound, 0)
            return max(100 - 5 * outside, 0) / 10
        }
        let spread = (bedtimes.max() ?? 0) - (bedtimes.min() ?? 0)
        let regularity = min(max((90 - spread) / 75, 0), 1) * 10
        return duration + efficiency + share(.deep, 13...23) + share(.rem, 20...25) + regularity
    }
}

/// One night of the week, for the Recovery card's chart.
struct NightSummary: Identifiable {
    var day: Date
    var resting: Double?
    var hrv: Double?
    var sleep: Double?
    var stress: Double?
    var id: Date { day }

    /// The seven days ending on `day`, oldest first.
    static func week(band: BandData, to day: Date, calendar: Calendar = .current) -> [NightSummary] {
        func mean(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        return (0..<7).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: day) else { return nil }
            let night = band.night(endingOn: date)
            let hrv = night.flatMap { night in
                mean(band.hrv.filter { $0.date >= night.start && $0.date <= night.end }.map { log($0.value) }).map { exp($0) }
            }
            return NightSummary(day: date, resting: band.restingHeartRate(on: date), hrv: hrv, sleep: night?.asleepHours,
                                stress: mean(band.stress.filter { calendar.isDate($0.date, inSameDayAs: date) }.map(\.value)))
        }
    }
}

private extension Date {
    /// So bedtimes either side of midnight sit next to each other.
    func minutesSinceNoon(_ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: self)
        return ((parts.hour ?? 0) * 60 + (parts.minute ?? 0) + 12 * 60) % (24 * 60)
    }
}
