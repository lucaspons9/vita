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

    /// `samples` are one minute each: when it starts and the meters in it.
    static func walks(minutes samples: [(start: Date, meters: Double)], now: Date) -> [DetectedWalk] {
        var groups: [[(start: Date, meters: Double)]] = []
        var lastMoving: Date?
        var pause: [(start: Date, meters: Double)] = []
        for sample in samples.sorted(by: { $0.start < $1.start }) {
            guard sample.meters >= movingMeters else {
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
            guard length >= Double(minMinutes), meters / length >= minMetersPerMinute,
                  now.timeIntervalSince(interval.end) >= Double(settleMinutes) * 60 else { return nil }
            return DetectedWalk(interval: interval, meters: meters)
        }
    }

    /// The latest walk still worth asking about: not answered before and not already logged. A walk, run or hike
    /// logged by hand that day counts as this one, since its time is only a guess.
    static func suggestion(from walks: [DetectedWalk], answered: [DateInterval], logged: [Workout]) -> DetectedWalk? {
        walks.last { walk in
            let overlaps = { (other: DateInterval) in
                other.start < walk.interval.end && other.end > walk.interval.start
            }
            return !answered.contains(where: overlaps) && !logged.contains { w in
                overlaps(DateInterval(start: w.date, duration: Double(w.minutes * 60)))
                    || ([.walk, .run, .hike].contains(w.kind) && Calendar.current.isDate(w.date, inSameDayAs: walk.interval.start))
            }
        }
    }
}
