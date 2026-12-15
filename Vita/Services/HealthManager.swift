import Foundation
import HealthKit

final class HealthManager {
    private let store = HKHealthStore()
    private var observing = false

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        let read: Set<HKObjectType> = [
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.activeEnergyBurned),
            HKCategoryType(.sleepAnalysis),
            HKObjectType.workoutType(),
        ]
        let share: Set<HKSampleType> = [HKQuantityType(.dietaryEnergyConsumed)]
        do {
            try await store.requestAuthorization(toShare: share, read: read)
            return true
        } catch {
            return false
        }
    }

    /// Daily walking + running distance in meters for the last `days` days (oldest first, today last).
    func dailyDistance(days: Int) async -> [DayStat] {
        guard isAvailable else { return [] }
        let cal = Calendar.current
        let end = Date()
        guard let start = cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: end)) else { return [] }
        let predicate = HKSamplePredicate.quantitySample(
            type: HKQuantityType(.distanceWalkingRunning),
            predicate: HKQuery.predicateForSamples(withStart: start, end: end)
        )
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: predicate,
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1)
        )
        do {
            let collection = try await descriptor.result(for: store)
            var out: [DayStat] = []
            collection.enumerateStatistics(from: start, to: end) { stats, _ in
                out.append(DayStat(date: stats.startDate, value: stats.sumQuantity()?.doubleValue(for: .meter()) ?? 0))
            }
            return out
        } catch {
            return []
        }
    }

    /// Walking + running distance in meters between two moments (e.g. last week up to this time of the week).
    func distance(from start: Date, to end: Date) async -> Double? {
        guard isAvailable, start < end else { return nil }
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(
                type: HKQuantityType(.distanceWalkingRunning),
                predicate: HKQuery.predicateForSamples(withStart: start, end: end)
            ),
            options: .cumulativeSum
        )
        do {
            return try await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
        } catch {
            return nil
        }
    }

    /// Hours asleep per night for the last `days` days, attributed to the morning you woke up.
    func dailySleep(days: Int) async -> [DayStat] {
        guard isAvailable else { return [] }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: .now)
        guard let start = cal.date(byAdding: .hour, value: -(days * 24 + 6), to: todayStart) else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: .now))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }

        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let inBed = HKCategoryValueSleepAnalysis.inBed.rawValue
        var asleepByDay: [Date: [(Date, Date)]] = [:]
        var inBedByDay: [Date: [(Date, Date)]] = [:]
        for s in samples where asleep.contains(s.value) || s.value == inBed {
            // Anything ending after 18:00 belongs to the next morning.
            let shifted = s.endDate.addingTimeInterval(6 * 3600)
            let day = cal.startOfDay(for: shifted)
            if s.value == inBed {
                inBedByDay[day, default: []].append((s.startDate, s.endDate))
            } else {
                asleepByDay[day, default: []].append((s.startDate, s.endDate))
            }
        }

        return (0..<days).reversed().compactMap { offset -> DayStat? in
            guard let day = cal.date(byAdding: .day, value: -offset, to: todayStart) else { return nil }
            // Without a Watch or tracker, iPhone only logs "In Bed" from its sleep schedule; use it as the estimate.
            let intervals = asleepByDay[day] ?? inBedByDay[day] ?? []
            let merged = Self.merge(intervals)
            let seconds = merged.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) }
            return DayStat(date: day, value: seconds / 3600)
        }
    }

    /// Wakes the app when new walking distance or sleep land in Health, even when it isn't open.
    func observeChanges(_ onChange: @escaping @Sendable () async -> Void) {
        guard isAvailable, !observing else { return }
        observing = true
        let types: [(HKSampleType, HKUpdateFrequency)] = [
            (HKQuantityType(.distanceWalkingRunning), .hourly),
            (HKCategoryType(.sleepAnalysis), .immediate),
            (HKObjectType.workoutType(), .immediate),
        ]
        for (type, frequency) in types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                Task {
                    await onChange()
                    completion()
                }
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: frequency) { _, _ in }
        }
    }

    /// Workouts recorded by a Watch, Fitness or any app writing to Health, oldest first.
    func workouts(days: Int) async -> [Workout] {
        guard isAvailable else { return [] }
        let cal = Calendar.current
        guard let start = cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: .now)) else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: .now))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.map { w in
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
            return Workout(date: w.startDate, kind: WorkoutKind(w.workoutActivityType),
                           minutes: Int((w.duration / 60).rounded()), calories: Int(kcal.rounded()), fromHealth: true)
        }
    }

    func saveMeal(calories: Int, date: Date) async {
        guard isAvailable, calories > 0 else { return }
        let sample = HKQuantitySample(
            type: HKQuantityType(.dietaryEnergyConsumed),
            quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double(calories)),
            start: date, end: date
        )
        try? await store.save(sample)
    }

    /// Merge overlapping intervals so watch + phone samples aren't double counted.
    private static func merge(_ intervals: [(Date, Date)]) -> [(Date, Date)] {
        let sorted = intervals.sorted { $0.0 < $1.0 }
        var out: [(Date, Date)] = []
        for i in sorted {
            if let last = out.last, i.0 <= last.1 {
                out[out.count - 1].1 = max(last.1, i.1)
            } else {
                out.append(i)
            }
        }
        return out
    }
}

extension WorkoutKind {
    init(_ type: HKWorkoutActivityType) {
        switch type {
        case .traditionalStrengthTraining, .functionalStrengthTraining, .crossTraining, .coreTraining,
             .highIntensityIntervalTraining, .mixedCardio, .elliptical, .rowing, .stairClimbing:
            self = .gym
        case .running: self = .run
        case .walking: self = .walk
        case .cycling: self = .cycling
        case .swimming: self = .swim
        case .soccer, .basketball, .americanFootball, .rugby, .volleyball, .handball, .hockey:
            self = .teamSport
        case .tennis, .tableTennis, .badminton, .squash, .racquetball, .pickleball:
            self = .racket
        case .yoga, .pilates, .mindAndBody, .flexibility: self = .yoga
        case .hiking: self = .hike
        default: self = .other
        }
    }
}
