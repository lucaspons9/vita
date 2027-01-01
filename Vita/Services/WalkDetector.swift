import Foundation

/// A walk or run found in the walking distance, that the user may want to save as a workout.
struct DetectedWalk: Equatable, Identifiable {
    var id: Date { interval.start }
    var interval: DateInterval
    var meters: Double
    /// Set when the band's steps and heart rate already say it was a run.
    var running = false

    var minutes: Int { Int((interval.duration / 60).rounded()) }
    /// From the average pace: about 7.5 km/h or more is running.
    var looksLike: WorkoutKind { running || meters / max(interval.duration / 60, 1) >= 125 ? .run : .walk }
}

/// Finds long, steady stretches in minute by minute walking distance.
enum WalkDetector {
    /// A minute counts as moving from this many meters (2.7 km/h).
    static let movingMeters = 45.0
    /// Longest stop (a crossing, a shop window) that doesn't end a stretch, in minutes.
    static let maxPauseMinutes = 3
    static let minMinutes = 20
    /// Average over the whole stretch, pauses included (3.6 km/h), so pottering about doesn't count.
    static let minMetersPerMinute = 60.0
    /// Quiet time after a stretch before it counts as finished.
    static let settleMinutes = 10
    /// A minute counts as running from this many meters (6.9 km/h).
    static let runningMeters = 115.0
    static let minRunMinutes = 10
    /// Average over the whole run (7.5 km/h), the same pace `looksLike` calls a run.
    static let minRunMetersPerMinute = 125.0

    /// `samples` are one minute each: when it starts and the meters in it.
    static func walks(minutes samples: [(start: Date, meters: Double)], now: Date) -> [DetectedWalk] {
        stretches(samples, moving: movingMeters, atLeast: minMinutes, pace: minMetersPerMinute, now: now)
    }

    /// Finished runs, looked for on their own so that walking before and after doesn't slow their average.
    static func runs(minutes samples: [(start: Date, meters: Double)], now: Date) -> [DetectedWalk] {
        stretches(samples, moving: runningMeters, atLeast: minRunMinutes, pace: minRunMetersPerMinute, now: now)
    }

    /// What can be offered: the runs, plus the walks that aren't part of one, oldest first.
    static func found(minutes samples: [(start: Date, meters: Double)], now: Date) -> [DetectedWalk] {
        let runs = runs(minutes: samples, now: now)
        let others = walks(minutes: samples, now: now).filter { walk in
            !runs.contains { overlap($0.interval, walk.interval) }
        }
        return (runs + others).sorted { $0.interval.start < $1.interval.start }
    }

    /// Running steps in one of the band's 15-minute slots (about 133 a minute).
    static let bandRunSteps = 2000
    /// Fewer steps still count with the heart working this hard: a slot only partly spent running, or a slow jog.
    static let bandJogSteps = 1200
    static let bandJogHeart = 130.0

    /// Runs in what the band recorded. Times are only as fine as its 15-minute step slots.
    static func bandRuns(slots: [BandActivity], heart: [HeartSample], now: Date) -> [DetectedWalk] {
        let slot = 15.0 * 60
        var found: [DetectedWalk] = []
        for activity in slots.sorted(by: { $0.date < $1.date }) {
            let end = activity.date.addingTimeInterval(slot)
            let beats = heart.filter { $0.date >= activity.date && $0.date < end }.map(\.bpm)
            let average = beats.isEmpty ? 0 : beats.reduce(0, +) / Double(beats.count)
            guard activity.steps >= bandRunSteps || (activity.steps >= bandJogSteps && average >= bandJogHeart)
            else { continue }
            if let last = found.last, last.interval.end == activity.date {
                found[found.count - 1].interval.duration += slot
                found[found.count - 1].meters += Double(activity.meters)
            } else {
                found.append(DetectedWalk(interval: DateInterval(start: activity.date, duration: slot),
                                          meters: Double(activity.meters), running: true))
            }
        }
        return found.filter { now.timeIntervalSince($0.interval.end) >= Double(settleMinutes) * 60 }
    }

    /// Walking steps in a 15-minute slot (80 a minute). A walk needs two in a row.
    static let bandWalkSteps = 1200

    /// Walks in what the band recorded.
    static func bandWalks(slots: [BandActivity], now: Date) -> [DetectedWalk] {
        let slot = 15.0 * 60
        var found: [DetectedWalk] = []
        for activity in slots.sorted(by: { $0.date < $1.date }) where activity.steps >= bandWalkSteps {
            if let last = found.last, last.interval.end == activity.date {
                found[found.count - 1].interval.duration += slot
                found[found.count - 1].meters += Double(activity.meters)
            } else {
                found.append(DetectedWalk(interval: DateInterval(start: activity.date, duration: slot),
                                          meters: Double(activity.meters)))
            }
        }
        return found.filter { $0.interval.duration >= 2 * slot && now.timeIntervalSince($0.interval.end) >= Double(settleMinutes) * 60 }
    }

    /// One source per day, like the step totals: where the band counted steps, only what it saw; on other days,
    /// what the iPhone saw. Oldest first.
    static func combined(slots: [BandActivity], heart: [HeartSample], phone: [DetectedWalk], now: Date,
                         calendar: Calendar = .current) -> [DetectedWalk] {
        let runs = bandRuns(slots: slots, heart: heart, now: now)
        let walks = bandWalks(slots: slots, now: now).filter { walk in
            !runs.contains { overlap($0.interval, walk.interval) }
        }
        let bandDays = Set(slots.map { calendar.startOfDay(for: $0.date) })
        let others = phone.filter { !bandDays.contains(calendar.startOfDay(for: $0.interval.start)) }
        return (runs + walks + others).sorted { $0.interval.start < $1.interval.start }
    }

    private static func overlap(_ a: DateInterval, _ b: DateInterval) -> Bool {
        a.start < b.end && a.end > b.start
    }

    private static func stretches(_ samples: [(start: Date, meters: Double)], moving: Double, atLeast: Int,
                                  pace: Double, now: Date) -> [DetectedWalk] {
        var groups: [[(start: Date, meters: Double)]] = []
        var lastMoving: Date?
        var pause: [(start: Date, meters: Double)] = []
        for sample in samples.sorted(by: { $0.start < $1.start }) {
            guard sample.meters >= moving else {
                pause.append(sample)
                continue
            }
            if let last = lastMoving, sample.start.timeIntervalSince(last) <= Double(maxPauseMinutes + 1) * 60 {
                let inside = pause.filter { $0.start > last }
                groups[groups.count - 1] += inside + [sample]
            } else {
                groups.append([sample])
            }
            lastMoving = sample.start
            pause = []
        }
        return groups.compactMap { group in
            guard let first = group.first, let last = group.last else { return nil }
            let interval = DateInterval(start: first.start, end: last.start.addingTimeInterval(60))
            let meters = group.reduce(0) { $0 + $1.meters }
            let length = interval.duration / 60
            guard length >= Double(atLeast), meters / length >= pace,
                  now.timeIntervalSince(interval.end) >= Double(settleMinutes) * 60 else { return nil }
            return DetectedWalk(interval: interval, meters: meters)
        }
    }

    /// The latest walk still worth asking about: not answered before and not already logged. A walk, run or hike
    /// logged by hand that day counts as this one, since its time is only a guess.
    static func suggestion(from walks: [DetectedWalk], answered: [DateInterval], logged: [Workout]) -> DetectedWalk? {
        walks.last { walk in
            let overlaps = { (other: DateInterval) in overlap(other, walk.interval) }
            return !answered.contains(where: overlaps) && !logged.contains { w in
                overlaps(DateInterval(start: w.date, duration: Double(w.minutes * 60)))
                    || ([.walk, .run, .hike].contains(w.kind) && Calendar.current.isDate(w.date, inSameDayAs: walk.interval.start))
            }
        }
    }
}
