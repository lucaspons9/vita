import Foundation
import HealthKit

final class HealthManager {
    private let store = HKHealthStore()
    private var observing = false

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        let read: Set<HKObjectType> = [HKQuantityType(.distanceWalkingRunning), HKQuantityType(.stepCount)]
        do {
            try await store.requestAuthorization(toShare: [], read: read)
            return true
        } catch {
            return false
        }
    }

    /// Daily walking + running distance in meters for the last `days` days (oldest first, today last).
    func dailyDistance(days: Int) async -> [DayStat] {
        await daily(HKQuantityType(.distanceWalkingRunning), in: .meter(), days: days)
    }

    /// Daily steps, like `dailyDistance`.
    func dailySteps(days: Int) async -> [DayStat] {
        await daily(HKQuantityType(.stepCount), in: .count(), days: days)
    }

    private func daily(_ type: HKQuantityType, in unit: HKUnit, days: Int) async -> [DayStat] {
        guard isAvailable else { return [] }
        let cal = Calendar.current
        let end = Date()
        guard let start = cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: end)) else { return [] }
        let predicate = HKSamplePredicate.quantitySample(
            type: type,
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
                out.append(DayStat(date: stats.startDate, value: stats.sumQuantity()?.doubleValue(for: unit) ?? 0))
            }
            return out
        } catch {
            return []
        }
    }

    /// Walking + running distance in meters for each hour of `day` (empty when there's none).
    func hourlyDistance(on day: Date) async -> [DayStat] {
        await hourly(HKQuantityType(.distanceWalkingRunning), in: .meter(), on: day)
    }

    /// Steps for each hour of `day`.
    func hourlySteps(on day: Date) async -> [DayStat] {
        await hourly(HKQuantityType(.stepCount), in: .count(), on: day)
    }

    private func hourly(_ type: HKQuantityType, in unit: HKUnit, on day: Date) async -> [DayStat] {
        let start = Calendar.current.startOfDay(for: day)
        guard isAvailable, let next = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(
                type: type,
                predicate: HKQuery.predicateForSamples(withStart: start, end: next)
            ),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(hour: 1)
        )
        guard let collection = try? await descriptor.result(for: store) else { return [] }
        return collection.statistics()
            .filter { $0.startDate >= start && $0.startDate < next }
            .map { DayStat(date: $0.startDate, value: $0.sumQuantity()?.doubleValue(for: unit) ?? 0) }
    }

    /// Walking + running distance for each minute since `start`; Health merges what the iPhone and a watch both saw.
    func minuteDistance(since start: Date) async -> [(start: Date, meters: Double)] {
        guard isAvailable else { return [] }
        let end = Date()
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(
                type: HKQuantityType(.distanceWalkingRunning),
                predicate: HKQuery.predicateForSamples(withStart: start, end: end)
            ),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(minute: 1)
        )
        do {
            let collection = try await descriptor.result(for: store)
            var out: [(start: Date, meters: Double)] = []
            collection.enumerateStatistics(from: start, to: end) { stats, _ in
                out.append((stats.startDate, stats.sumQuantity()?.doubleValue(for: .meter()) ?? 0))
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

    /// Wakes the app when new walking distance lands in Health, even when it isn't open.
    func observeChanges(_ onChange: @escaping @Sendable () async -> Void) {
        guard isAvailable, !observing else { return }
        observing = true
        let type = HKQuantityType(.distanceWalkingRunning)
        let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
            guard error == nil else { completion(); return }
            Task {
                await onChange()
                completion()
            }
        }
        store.execute(query)
        store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
    }
}
