import AppIntents
import WidgetKit

/// −30 / +30 on the Quick log widget: changes last night's sleep right away.
struct AdjustSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Adjust last night's sleep"
    static var isDiscoverable = false

    @Parameter(title: "Minutes") var minutes: Int

    init() {}
    init(minutes: Int) { self.minutes = minutes }

    func perform() async throws -> some IntentResult {
        SharedStore.adjustSleep(minutes: minutes)
        SharedStore.reloadWidgets()
        return .result()
    }
}

/// One tap on a usual activity logs it (a second tap today undoes it). Doesn't open the app.
struct ToggleActivityIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a usual activity"
    static var isDiscoverable = false

    @Parameter(title: "Activity") var presetID: String

    init() {}
    init(presetID: String) { self.presetID = presetID }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: presetID) { SharedStore.togglePreset(id: id) }
        SharedStore.reloadWidgets()
        return .result()
    }
}

/// One tap on a dish logs it as that meal (a second tap today removes it). Doesn't open the app.
struct ToggleDishIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a dish"
    static var isDiscoverable = false

    @Parameter(title: "Dish") var dishID: String
    @Parameter(title: "Meal") var meal: String

    init() {}
    init(dishID: String, meal: String) {
        self.dishID = dishID
        self.meal = meal
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: dishID), let type = MealType(rawValue: meal) { SharedStore.toggleDish(id: id, as: type) }
        SharedStore.reloadWidgets()
        return .result()
    }
}
