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
