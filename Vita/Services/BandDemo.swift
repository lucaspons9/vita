import Foundation

/// Sample band data for `-demo`: a night for each day, heart rate every 5 minutes, steps and battery.
enum BandDemo {
    /// Stage and minutes of a 6h 18m night; other nights stretch it.
    private static let template: [(SleepStage, Double)] = [
        (.awake, 9), (.light, 28), (.deep, 30), (.light, 22), (.rem, 14), (.light, 40), (.deep, 22), (.light, 18),
        (.awake, 6), (.rem, 20), (.light, 46), (.deep, 10), (.light, 26), (.awake, 8), (.rem, 25), (.light, 34),
        (.rem, 20), (.light, 23), (.awake, 8),
    ]

    static let battery = BandBattery(percent: 78, charging: false)
    static let stepsPerMeter = 1.4

    /// `sleep` is hours asleep per wake-up day, `walks` meters walked per day.
    static func make(sleep: [DayStat], walks: [DayStat], workouts: [Workout], wakeMinutes: Int, now: Date = .now) -> BandData {
        var rng = SeededGenerator(seed: 7)
        let asleep = template.filter { $0.0 != .awake }.reduce(0) { $0 + $1.1 }
        let nights = sleep.compactMap { stat -> BandNight? in
            let scale = stat.value * 60 / asleep
            var at = stat.date.at(minutes: wakeMinutes).addingTimeInterval(-template.reduce(0) { $0 + $1.1 } * scale * 60)
            return BandNight(stretches: template.map { stage, minutes in
                let start = at
                at = at.addingTimeInterval(minutes * scale * 60)
                return .init(stage: stage, start: start, end: at)
            })
        }
        .filter { $0.end <= now }

        guard let first = nights.first?.start else { return BandData() }
        // Today's resting heart rate sits a little above the usual.
        let floors = nights.map { night in
            Calendar.current.isDate(night.end, inSameDayAs: now) ? 56 : Double.random(in: 50...56, using: &rng)
        }
        let step: TimeInterval = 5 * 60
        let count = Int(now.timeIntervalSince(first) / step)
        var nightIndex = 0
        let heart = (0...count).map { i -> HeartSample in
            let date = now.addingTimeInterval(-Double(count - i) * step)
            while nightIndex < nights.count - 1, nights[nightIndex].end < date { nightIndex += 1 }
            let night = nights[nightIndex]
            let t = Double(i)
            let noise = Double.random(in: -1.5...1.5, using: &rng)
            if workouts.contains(where: { date >= $0.date && date <= $0.date.addingTimeInterval(Double($0.minutes) * 60) }) {
                return HeartSample(date: date, bpm: 128 + 6 * sin(t) + noise)
            }
            if date >= night.start, date <= night.end {
                let left = night.end.timeIntervalSince(date) / night.end.timeIntervalSince(night.start)
                return HeartSample(date: date, bpm: floors[nightIndex] + 6 * left + sin(t / 5) + noise / 2)
            }
            return HeartSample(date: date, bpm: 72 + 4 * sin(t / 9) + 3 * sin(t / 23) + noise)
        }
        var hrv: [BandReading] = [], stress: [BandReading] = []
        var date = first
        while date <= now {
            let asleep = nights.contains { date >= $0.start && date <= $0.end }
            if asleep { hrv.append(.init(date: date, value: .random(in: 40...52, using: &rng))) }
            stress.append(.init(date: date, value: .random(in: asleep ? 10...25 : 22...48, using: &rng)))
            date.addTimeInterval(1800)
        }
        // One slot an hour is enough for the charts.
        let activity = walks.flatMap { walk in
            hourlyWalk(total: walk.value, on: walk.date, now: now).compactMap { hour -> BandActivity? in
                let steps = Int((hour.value * stepsPerMeter).rounded())
                guard steps > 0 else { return nil }
                return BandActivity(date: hour.date, steps: steps, kcal: Double(steps) * 0.04, meters: Int(hour.value.rounded()))
            }
        }
        return BandData(heart: heart, nights: nights, hrv: hrv, stress: stress, activity: activity)
    }

    /// A day's walking spread over its hours, busiest around commutes and lunch; nothing after `now`.
    static func hourlyWalk(total: Double, on day: Date, now: Date = .now) -> [DayStat] {
        let weights: [Double] = [0, 0, 0, 0, 0, 0, 0, 3, 6, 1, 1, 2, 2, 6, 1, 2, 2, 7, 4, 2, 1, 1, 0, 0]
        let hours = weights.enumerated()
            .map { DayStat(date: day.at(minutes: $0.offset * 60), value: $0.element) }
            .filter { $0.date <= now }
        let sum = hours.reduce(0) { $0 + $1.value }
        guard sum > 0 else { return [] }
        return hours.map { DayStat(date: $0.date, value: $0.value / sum * total) }
    }
}
