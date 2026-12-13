import Foundation
import WidgetKit

enum WidgetKind {
    static let sleep = "VitaSleepWidget"
    static let activity = "VitaActivityWidget"
    static let food = "VitaFoodWidget"
}

/// Data the app and the widgets both read and write, kept in the App Group.
/// The app reloads it whenever it becomes active, so edits made from a widget are picked up.
enum SharedStore {
    private static var defaults: UserDefaults { AppGroup.defaults }

    static func dayKey(_ date: Date, calendar cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func decode<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func encode<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    static var sleepLogs: [SleepLog] {
        get { decode("sleepLogs") ?? [] }
        set { encode(newValue, "sleepLogs") }
    }

    static var workoutLogs: [Workout] {
        get { decode("workoutLogs") ?? [] }
        set { encode(newValue, "workoutLogs") }
    }

    static var activityPresets: [ActivityPreset] {
        get { decode("activityPresets") ?? [] }
        set { encode(newValue, "activityPresets") }
    }

    static var usualDay: UsualDay? {
        get { decode("usualDay") }
        set { encode(newValue, "usualDay") }
    }

    /// −/+ percentage on the usual day, by day key ("2026-12-13": 10).
    static var foodAdjustments: [String: Int] {
        get { decode("foodAdjustments") ?? [:] }
        set { encode(newValue, "foodAdjustments") }
    }

    static func foodPercent(on day: Date = .now) -> Int { foodAdjustments[dayKey(day)] ?? 0 }

    /// Today's percentage ± `step`, kept between −50% and +50%; nil resets to the usual day.
    static func adjustFood(by step: Int?, now: Date = .now) {
        var all = foodAdjustments
        let key = dayKey(now)
        let next = step.map { min(max((all[key] ?? 0) + $0, -50), 50) } ?? 0
        all[key] = next == 0 ? nil : next
        // Keep about two months.
        if all.count > 70 { all = all.filter { $0.key >= dayKey(now.addingTimeInterval(-60 * 86400)) } }
        foodAdjustments = all
    }

    // MARK: Sleep widget

    private struct Draft: Codable {
        var day: String
        var hours: Double
    }

    /// Last night as the Sleep widget shows it: the unsaved −/+ value if there is one, else what's known.
    static func sleepShown(snapshot: WidgetSnapshot, now: Date = .now) -> (hours: Double, edited: Bool) {
        if let d: Draft = decode("sleepDraft"), d.day == dayKey(now) { return (d.hours, true) }
        return (snapshot.lastNight, false)
    }

    static func adjustSleep(minutes: Int, now: Date = .now) {
        let snapshot = WidgetSnapshot.load() ?? .placeholder
        let current = sleepShown(snapshot: snapshot, now: now).hours
        let hours = min(max(((current * 60 + Double(minutes)) / 15).rounded() * 15 / 60, 0), 14)
        encode(Draft(day: dayKey(now), hours: hours), "sleepDraft")
    }

    /// Saves the shown value as last night's sleep (the night that ended this morning).
    static func saveSleep(now: Date = .now) {
        guard var snapshot = WidgetSnapshot.load() else { return }
        let hours = sleepShown(snapshot: snapshot, now: now).hours
        let key = dayKey(now)
        sleepLogs = Array(sleepLogs.filter { $0.day != key }.suffix(60)) + [SleepLog(day: key, hours: hours, quality: nil)]
        defaults.removeObject(forKey: "sleepDraft")
        snapshot.setLastNight(hours, source: .saved)
        snapshot.save()
    }

    // MARK: Activity widget

    static func logPreset(id: UUID, now: Date = .now) {
        guard let preset = activityPresets.first(where: { $0.id == id }) else { return }
        var snapshot = WidgetSnapshot.load() ?? .placeholder
        workoutLogs = Array(workoutLogs.suffix(500)) + [preset.workout(at: now, weightKg: snapshot.weightKg)]
        snapshot.weekWorkoutMinutes += preset.minutes
        snapshot.lastActivity = preset.title
        snapshot.lastActivityAt = now
        snapshot.save()
    }

    static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
