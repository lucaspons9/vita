import Foundation
import WidgetKit

enum WidgetKind {
    /// The Quick log widget (it took over the Activity widget's kind).
    static let activity = "VitaActivityWidget"
    static let food = "VitaFoodWidget"
    /// The small Quick log: the same five buttons in a 2 × 2 square.
    static let quickLogMini = "VitaQuickLogMiniWidget"
    static let lockFood = "VitaLockFoodWidget"
    static let lockSleep = "VitaLockSleepWidget"
}

/// Data the app and the widgets both read and write, kept in the App Group.
/// The app reloads it whenever it becomes active, so taps on a widget are picked up.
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

    static var meals: [Meal] {
        get { decode("meals") ?? [] }
        set { encode(newValue, "meals") }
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

    static var dishes: [Dish] {
        get { decode("dishes") ?? [] }
        set { encode(newValue, "dishes") }
    }

    // MARK: Sleep

    /// −/+ on the Quick log widget: changes last night right away. Tomorrow starts again from your usual night.
    static func adjustSleep(minutes: Int, now: Date = .now) {
        guard var snapshot = WidgetSnapshot.load() else { return }
        let hours = min(max((snapshot.lastNight * 60 + Double(minutes)).rounded() / 60, 0), 14)
        let key = dayKey(now)
        let previous = sleepLogs.first { $0.day == key }
        sleepLogs = Array(sleepLogs.filter { $0.day != key }.suffix(60)) + [SleepLog(day: key, hours: hours, quality: previous?.quality)]
        snapshot.setLastNight(hours, source: .saved)
        snapshot.save()
    }

    // MARK: Activities

    /// Usual activities already logged today.
    static func presetsDoneToday(now: Date = .now) -> Set<UUID> {
        Set(workoutLogs.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }.compactMap(\.presetID))
    }

    /// Logs the activity as done now, or undoes it if it was already logged today.
    static func togglePreset(id: UUID, now: Date = .now) {
        guard let preset = activityPresets.first(where: { $0.id == id }) else { return }
        var snapshot = WidgetSnapshot.load() ?? .placeholder
        var logs = workoutLogs
        if let i = logs.lastIndex(where: { $0.presetID == id && Calendar.current.isDate($0.date, inSameDayAs: now) }) {
            snapshot.weekWorkoutMinutes = max(snapshot.weekWorkoutMinutes - logs[i].minutes, 0)
            logs.remove(at: i)
        } else {
            logs = Array(logs.suffix(500)) + [preset.workout(at: now, weightKg: snapshot.weightKg)]
            snapshot.weekWorkoutMinutes += preset.minutes
        }
        workoutLogs = logs
        snapshot.save()
    }

    // MARK: Band sync from the lock screen

    /// Set while a sync started from the widget runs.
    static var widgetSyncStarted: Date? {
        get { defaults.object(forKey: "widgetSyncStarted") as? Date }
        set { defaults.set(newValue, forKey: "widgetSyncStarted") }
    }

    /// The last sync from the widget didn't reach the band.
    static var widgetSyncFailed: Bool {
        get { defaults.bool(forKey: "widgetSyncFailed") }
        set { defaults.set(newValue, forKey: "widgetSyncFailed") }
    }

    static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
