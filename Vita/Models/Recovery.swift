import Foundation

/// How ready your body is after a night, against your own earlier nights (BAND_SPEC.md §3). A wellness indicator,
/// not a diagnosis.
struct Recovery {
    /// Earlier nights needed before there's a score; under `BandData.nightsForUsual` it's provisional.
    static let nightsForScore = 4

    /// The word next to the score. The cut-offs are Vita's own and not validated.
    enum Level: String, CaseIterable {
        case low, fair, good, great

        init(score: Int) {
            switch score {
            case ..<55: self = .low
            case ..<65: self = .fair
            case ..<80: self = .good
            default: self = .great
            }
        }

        var title: String { rawValue.capitalized }
    }

    /// One ingredient of the score.
    struct Part: Equatable, Identifiable {
        enum Kind: String, CaseIterable {
            case hrv, restingHeart, sleep

            var title: String {
                switch self {
                case .hrv: "HRV"
                case .restingHeart: "Resting heart rate"
                case .sleep: "Sleep"
                }
            }
        }

        var kind: Kind
        /// 0–100. The heart parts score 70 at your usual.
        var score: Double
        /// Share of the total, 0–1, after leaving out missing parts.
        var weight: Double
        var id: Kind { kind }
    }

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
    /// The night's sleep quality.
    var sleepQuality: SleepScore
    /// What the score is made of; empty without a score.
    var parts: [Part] = []
    /// One line on what moved the score most; nil without a score.
    var factor: String?

    var level: Level? { score.map { Level(score: $0) } }

    /// Nil when there's no night for `day`.
    init?(band: BandData, day: Date, sleepGoal: Double, sleepWeights: [SleepScore.Part.Kind: Double] = [:], now: Date = .now,
          calendar: Calendar = .current) {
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

        sleepQuality = SleepScore(night: night, goal: sleepGoal,
                                  bedtimes: SleepScore.bedtimes(band: band, day: day, night: night, calendar: calendar),
                                  weights: sleepWeights)

        func clamp(_ x: Double) -> Double { min(max(x, 0), 100) }
        var found: [Part] = []
        if let hrvNow, let s = hrvStats {
            found.append(Part(kind: .hrv, score: clamp(70 + 20 * (hrvNow - s.mean) / s.sd), weight: 0.40))
        }
        if let restingNow, let s = restingStats {
            found.append(Part(kind: .restingHeart, score: clamp(70 - 20 * (restingNow - s.mean) / s.sd), weight: 0.25))
        }
        // It needs at least one heart reading besides sleep.
        if !found.isEmpty {
            found.append(Part(kind: .sleep, score: sleepQuality.exact, weight: 0.35))
            let weight = found.reduce(0) { $0 + $1.weight }
            score = Int((found.reduce(0) { $0 + $1.score * $1.weight } / weight).rounded())
            let shares = found.map { Part(kind: $0.kind, score: $0.score, weight: $0.weight / weight) }
            parts = shares
            factor = Self.mainFactor(shares, asleep: night.asleepHours, goal: sleepGoal)
        }
    }

    /// The part furthest from a usual day (70), by how much it counts.
    private static func mainFactor(_ parts: [Part], asleep: Double, goal: Double) -> String {
        func pull(_ part: Part) -> Double { (part.score - 70) * part.weight }
        guard let main = parts.max(by: { abs(pull($0)) < abs(pull($1)) }), abs(pull(main)) >= 3 else {
            return "Close to your usual"
        }
        let up = pull(main) > 0
        switch main.kind {
        case .hrv: return up ? "HRV above your usual" : "HRV below your usual"
        case .restingHeart: return up ? "Resting heart rate lower than usual" : "Resting heart rate higher than usual"
        case .sleep:
            if up { return "A good night's sleep helped" }
            return asleep < goal - 0.5 ? "Short sleep held it back" : "Sleep quality held it back"
        }
    }

    static func sleepScore(_ night: BandNight, goal: Double, bedtimes: [Double]) -> Double {
        SleepScore(night: night, goal: goal, bedtimes: bedtimes).exact
    }
}

/// Sleep quality out of 100 (BAND_SPEC.md §3). The weights are Vita's own, not an industry standard.
struct SleepScore: Equatable {
    struct Part: Equatable, Identifiable {
        enum Kind: String, CaseIterable {
            case duration, efficiency, deep, rem, regularity

            var title: String {
                switch self {
                case .duration: "Time asleep"
                case .efficiency: "Asleep while in bed"
                case .deep: "Deep sleep"
                case .rem: "REM sleep"
                case .regularity: "Regular bedtime"
                }
            }

            var maxPoints: Double {
                switch self {
                case .duration: 50
                case .efficiency: 20
                case .deep, .rem, .regularity: 10
                }
            }

            /// How full points are earned.
            var target: String {
                switch self {
                case .duration: "Reach your sleep goal"
                case .efficiency: "90% or more"
                case .deep: "13–23% of the night"
                case .rem: "20–25% of the night"
                case .regularity: "Bedtimes within 15 min over a week"
                }
            }
        }

        var kind: Kind
        /// The most this part can earn: its weight.
        var maxPoints: Double
        /// Earned, out of `maxPoints`.
        var points: Double
        /// What was measured: hours (duration), percent (efficiency, deep, REM) or minutes of spread (regularity).
        var value: Double
        var id: Kind { kind }
    }

    /// In the order of `Part.Kind.allCases`.
    var parts: [Part]

    var exact: Double { parts.reduce(0) { $0 + $1.points } }
    var total: Int { Int(exact.rounded()) }

    /// `bedtimes` in minutes after noon, this night's included.
    /// `weights` are the points each part is worth; a part left out keeps Vita's own.
    init(night: BandNight, goal: Double, bedtimes: [Double], weights: [Part.Kind: Double] = [:]) {
        func most(_ kind: Part.Kind) -> Double { weights[kind] ?? kind.maxPoints }
        func part(_ kind: Part.Kind, _ fraction: Double, _ value: Double) -> Part {
            Part(kind: kind, maxPoints: most(kind), points: fraction * most(kind), value: value)
        }
        let asleep = night.asleepHours
        let inBed = night.end.timeIntervalSince(night.start) / 3600
        let efficiency = asleep / max(inBed, 0.1)
        func share(_ kind: Part.Kind, _ stage: SleepStage, _ range: ClosedRange<Double>) -> Part {
            let percent = night.seconds(in: stage) / 36 / max(asleep, 0.1)
            let outside = max(range.lowerBound - percent, percent - range.upperBound, 0)
            return part(kind, max(100 - 5 * outside, 0) / 100, percent)
        }
        let spread = (bedtimes.max() ?? 0) - (bedtimes.min() ?? 0)
        parts = [
            part(.duration, min(asleep / max(goal, 1), 1), asleep),
            part(.efficiency, min(max((efficiency - 0.7) / 0.2, 0), 1), efficiency * 100),
            share(.deep, .deep, 13...23),
            share(.rem, .rem, 20...25),
            part(.regularity, min(max((90 - spread) / 75, 0), 1), spread),
        ]
    }

    /// The night that ended on the morning of `day`, or nil when the band didn't record one.
    init?(band: BandData, day: Date, goal: Double, weights: [Part.Kind: Double] = [:], calendar: Calendar = .current) {
        guard let night = band.night(endingOn: day) else { return nil }
        self.init(night: night, goal: goal, bedtimes: Self.bedtimes(band: band, day: day, night: night, calendar: calendar),
                  weights: weights)
    }

    /// This night's bedtime and those of the six recorded nights before it.
    static func bedtimes(band: BandData, day: Date, night: BandNight, calendar: Calendar) -> [Double] {
        (band.nightDays(before: day).suffix(6).compactMap { band.night(endingOn: $0) } + [night])
            .map { Double($0.start.minutesSinceNoon(calendar)) }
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
