import Foundation
import WidgetKit

enum WidgetKind {
    /// The Quick log widget (it took over the Activity widget's kind).
    static let activity = "VitaActivityWidget"
    static let food = "VitaFoodWidget"
    static let dishes = "VitaDishesWidget"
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
        let hours = min(max(((snapshot.lastNight * 60 + Double(minutes)) / 15).rounded() * 15 / 60, 0), 14)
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

    // MARK: Dishes

    static func dishKey(_ dish: UUID, _ meal: MealType) -> String { "\(dish.uuidString)|\(meal.rawValue)" }

    /// "dishID|meal" for each dish logged today, so the widget can show it as ticked.
    static func dishesDoneToday(now: Date = .now) -> Set<String> {
        Set(meals.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }
            .compactMap { m in m.dishID.map { dishKey($0, m.type) } })
    }

    /// Logs the dish as that meal now, or removes it if it was already logged as that meal today.
    static func toggleDish(id: UUID, as type: MealType, now: Date = .now) {
        guard let dish = dishes.first(where: { $0.id == id }) else { return }
        var snapshot = WidgetSnapshot.load() ?? .placeholder
        var all = meals
        if let i = all.lastIndex(where: { $0.dishID == id && $0.type == type && Calendar.current.isDate($0.date, inSameDayAs: now) }) {
            snapshot.calories = max(snapshot.calories - all[i].calories, 0)
            snapshot.mealsToday = max(snapshot.mealsToday - 1, 0)
            all.remove(at: i)
        } else {
            all.append(dish.logged(as: type, at: now))
            snapshot.calories += dish.calories
            snapshot.mealsToday += 1
        }
        meals = all
        if !snapshot.foodWeek.isEmpty { snapshot.foodWeek[snapshot.foodWeek.count - 1] = snapshot.calories }
        snapshot.save()
    }

    static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}
