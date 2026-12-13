import AppIntents
import WidgetKit

/// −/+ on the Sleep widget. Changes what's shown; nothing is stored until Save.
struct AdjustSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Adjust last night's sleep"
    static var isDiscoverable = false

    @Parameter(title: "Minutes") var minutes: Int

    init() {}
    init(minutes: Int) { self.minutes = minutes }

    func perform() async throws -> some IntentResult {
        SharedStore.adjustSleep(minutes: minutes)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.sleep)
        return .result()
    }
}

struct SaveSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Save last night's sleep"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        SharedStore.saveSleep()
        SharedStore.reloadWidgets()
        return .result()
    }
}

/// One tap on a default activity ("Run 7 km") logs it as done now.
struct LogActivityIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a default activity"
    static var isDiscoverable = false

    @Parameter(title: "Activity") var presetID: String

    init() {}
    init(presetID: String) { self.presetID = presetID }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: presetID) { SharedStore.logPreset(id: id) }
        SharedStore.reloadWidgets()
        return .result()
    }
}

/// −10% / +10% on today's usual day of food, or back to the usual day.
struct AdjustFoodIntent: AppIntent {
    static var title: LocalizedStringResource = "Adjust today's food"
    static var isDiscoverable = false

    /// 0 resets to the usual day.
    @Parameter(title: "Percent") var percent: Int

    init() {}
    init(percent: Int) { self.percent = percent }

    func perform() async throws -> some IntentResult {
        SharedStore.adjustFood(by: percent == 0 ? nil : percent)
        SharedStore.reloadWidgets()
        return .result()
    }
}
