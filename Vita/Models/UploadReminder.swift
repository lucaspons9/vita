import Foundation

/// The reminder to log data: what, at what time, on which days. By default food, every day at 22:00.
struct UploadReminder: Codable, Equatable {
    var enabled = true
    var kind = LogKind.food
    /// Minutes after midnight.
    var minutes = 22 * 60
    /// `Calendar` weekdays (1 = Sunday … 7 = Saturday).
    var weekdays: Set<Int> = Set(1...7)

    var isDaily: Bool { weekdays.count == 7 }

    var title: String {
        switch kind {
        case .food: "Log what you ate"
        case .workout: "Log your workout"
        case .sleep: "Log your sleep"
        }
    }

    var body: String {
        switch kind {
        case .food: "Add today's food before the day ends. Tap to log it."
        case .workout: "Did you train today? Tap to log it."
        case .sleep: "Add how long you slept last night. Tap to log it."
        }
    }

    /// When the repeating triggers fire: one a day, or one per picked weekday.
    var fireComponents: [DateComponents] {
        let time = DateComponents(hour: minutes / 60, minute: minutes % 60)
        if isDaily { return [time] }
        return weekdays.sorted().map { DateComponents(hour: time.hour, minute: time.minute, weekday: $0) }
    }
}
