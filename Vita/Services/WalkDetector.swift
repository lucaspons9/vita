import Foundation

/// A walk or run found in the walking distance, that the user may want to save as a workout.
struct DetectedWalk: Equatable, Identifiable {
    var id: Date { interval.start }
    var interval: DateInterval
    var meters: Double

    var minutes: Int { Int((interval.duration / 60).rounded()) }
    /// From the average pace: about 7.5 km/h or more is running.
    var looksLike: WorkoutKind { meters / max(interval.duration / 60, 1) >= 125 ? .run : .walk }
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

    /// The runs to add without asking: not added or turned down before, and not already logged. A run logged by
    /// hand that day counts as this one, since its time is only a guess.
    static func runsToAdd(_ runs: [DetectedWalk], answered: [DateInterval], logged: [Workout]) -> [DetectedWalk] {
        runs.filter { run in
            !answered.contains { overlap($0, run.interval) } && !logged.contains { w in
                overlap(DateInterval(start: w.date, duration: Double(w.minutes * 60)), run.interval)
                    || (w.kind == .run && w.auto != true && Calendar.current.isDate(w.date, inSameDayAs: run.interval.start))
            }
        }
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
