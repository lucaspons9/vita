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


/// The app sets this at launch; the widget extension never does.
enum BandSyncHook {
    @MainActor static var run: (@MainActor () async -> Void)?
}

/// Sync on the lock screen widget. A LiveActivityIntent runs in the app's process without opening the app,
/// which Bluetooth needs; no Live Activity is started.
struct SyncBandIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Sync band"
    static var isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await BandSyncHook.run?()
        return .result()
    }
}
