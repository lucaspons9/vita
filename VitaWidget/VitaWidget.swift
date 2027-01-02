import AppIntents
import SwiftUI
import WidgetKit

struct VitaEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct VitaProvider: TimelineProvider {
    func placeholder(in context: Context) -> VitaEntry {
        VitaEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (VitaEntry) -> Void) {
        completion(VitaEntry(date: .now, snapshot: context.isPreview ? .placeholder : (WidgetSnapshot.load() ?? .placeholder)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<VitaEntry>) -> Void) {
        let entry = VitaEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .placeholder)
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct VitaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: VitaEntry

    private var s: WidgetSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: s.calorieProgress) {
                Image(systemName: "flame.fill")
            } currentValueLabel: {
                Text("\(max(s.calorieGoal - s.calories, 0))")
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(s.nextTitle).font(.headline).widgetAccentable()
                Text(s.nextDetail).font(.caption).lineLimit(2)
            }
        case .accessoryInline:
            Text("\(max(s.calorieGoal - s.calories, 0)) kcal left · \(formatKm(s.walkedKm)) walked")
        case .systemMedium:
            HStack(spacing: 16) {
                rings.frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 6) {
                    Text("NEXT UP").font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(Palette.secondary)
                    Text(s.nextTitle).font(.system(size: 16, weight: .bold)).lineLimit(2)
                    Text(s.nextDetail).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(3)
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        stat("flame.fill", "\(s.calories)", Palette.food)
                        stat("figure.walk", formatKm(s.walkedKm), Palette.steps)
                        stat("moon.fill", String(format: "%.1fh", s.sleepHours), Palette.sleep)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.ink)
        default:
            VStack(alignment: .leading, spacing: 8) {
                rings.frame(maxWidth: .infinity)
                HStack {
                    stat("flame.fill", "\(max(s.calorieGoal - s.calories, 0)) left", Palette.food)
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(Palette.ink)
        }
    }

    private var rings: some View {
        ZStack {
            RingView(progress: s.calorieProgress, color: Palette.food, lineWidth: 11)
            RingView(progress: s.walkProgress, color: Palette.steps, lineWidth: 11).padding(14)
            RingView(progress: s.sleepProgress, color: Palette.sleep, lineWidth: 11).padding(28)
        }
    }

    private func stat(_ symbol: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(value)
        }
        .font(.system(size: 12, weight: .semibold))
    }
}

struct VitaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VitaWidget", provider: VitaProvider()) { entry in
            VitaWidgetView(entry: entry)
                .vitaWidgetStyle()
        }
        .configurationDisplayName("Today")
        .description("Food, distance walked and sleep at a glance, plus what to do next.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct VitaScoreWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: VitaEntry

    private var s: WidgetSnapshot { entry.snapshot }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(s.score.total), in: 0...100) {
                Text("Vita")
            } currentValueLabel: {
                Text("\(s.score.total)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .systemMedium:
            HStack(spacing: 18) {
                ScoreDial(score: s.score.total, lineWidth: 12, fontSize: 38)
                    .frame(width: 112, height: 112)
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("VITA SCORE").font(.system(size: 10, weight: .semibold)).tracking(1)
                            .foregroundStyle(Palette.secondary)
                        Spacer(minLength: 4)
                        if let delta = s.weekDelta { DeltaBadge(delta: delta) }
                    }
                    ForEach(VitaScore.Part.allCases, id: \.self) { PartBar(part: $0, value: s.score.value($0)) }
                    Text(s.score.hint).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            .foregroundStyle(Palette.ink)
        default:
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(s.score.total)").font(.system(size: 44, weight: .bold, design: .rounded))
                    Spacer(minLength: 0)
                    if let delta = s.weekDelta {
                        Text("\(delta >= 0 ? "+" : "")\(delta)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(delta >= 0 ? Palette.steps : Palette.secondary)
                    }
                }
                Text("Vita Score").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
                Spacer(minLength: 0)
                ForEach(VitaScore.Part.allCases, id: \.self) { PartBar(part: $0, value: s.score.value($0)) }
            }
            .foregroundStyle(Palette.ink)
        }
    }
}

struct VitaScoreWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VitaScoreWidget", provider: VitaProvider()) { entry in
            VitaScoreWidgetView(entry: entry)
                .vitaWidgetStyle()
        }
        .configurationDisplayName("Vita Score")
        .description("One number for your day: sleep, activity and food.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

// MARK: Interactive widgets

struct ActionEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let presets: [ActivityPreset]
    let presetsDone: Set<UUID>

    static func current(preview: Bool = false) -> ActionEntry {
        if preview {
            return ActionEntry(date: .now, snapshot: .placeholder,
                               presets: [ActivityPreset(kind: .run, minutes: 40, distanceKm: 7), ActivityPreset(kind: .gym, minutes: 30)],
                               presetsDone: [])
        }
        return ActionEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .placeholder,
                           presets: SharedStore.activityPresets, presetsDone: SharedStore.presetsDoneToday())
    }
}

struct ActionProvider: TimelineProvider {
    func placeholder(in context: Context) -> ActionEntry { .current(preview: true) }

    func getSnapshot(in context: Context, completion: @escaping (ActionEntry) -> Void) {
        completion(.current(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ActionEntry>) -> Void) {
        // Refresh after midnight too, so ticks and last night reset for the new day.
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400)).addingTimeInterval(60)
        completion(Timeline(entries: [.current()], policy: .after(min(midnight, .now.addingTimeInterval(30 * 60)))))
    }
}

// MARK: Edit Widget (which two activities Quick log shows)

struct PresetEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
    static var defaultQuery = PresetQuery()

    let id: String
    let title: String
    let symbol: String

    init(_ preset: ActivityPreset) {
        id = preset.id.uuidString
        title = preset.title
        symbol = preset.kind.symbol
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", image: .init(systemName: symbol))
    }
}

struct PresetQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [PresetEntity] {
        SharedStore.activityPresets.filter { identifiers.contains($0.id.uuidString) }.map(PresetEntity.init)
    }

    func suggestedEntities() async throws -> [PresetEntity] {
        SharedStore.activityPresets.map(PresetEntity.init)
    }
}

struct FirstPresetOptions: DynamicOptionsProvider {
    func results() async throws -> [PresetEntity] { SharedStore.activityPresets.map(PresetEntity.init) }
    func defaultResult() async -> PresetEntity? { SharedStore.activityPresets.first.map(PresetEntity.init) }
}

struct SecondPresetOptions: DynamicOptionsProvider {
    func results() async throws -> [PresetEntity] { SharedStore.activityPresets.map(PresetEntity.init) }
    func defaultResult() async -> PresetEntity? { SharedStore.activityPresets.dropFirst().first.map(PresetEntity.init) }
}

struct QuickLogConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Quick log"
    static var description = IntentDescription("Choose the two activities to show.")

    @Parameter(title: "First activity", optionsProvider: FirstPresetOptions())
    var first: PresetEntity?

    @Parameter(title: "Second activity", optionsProvider: SecondPresetOptions())
    var second: PresetEntity?
}

struct QuickLogProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ActionEntry { .current(preview: true) }

    func snapshot(for configuration: QuickLogConfigIntent, in context: Context) async -> ActionEntry {
        entry(configuration, preview: context.isPreview)
    }

    func timeline(for configuration: QuickLogConfigIntent, in context: Context) async -> Timeline<ActionEntry> {
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400)).addingTimeInterval(60)
        return Timeline(entries: [entry(configuration)], policy: .after(min(midnight, .now.addingTimeInterval(30 * 60))))
    }

    private func entry(_ configuration: QuickLogConfigIntent, preview: Bool = false) -> ActionEntry {
        let all = ActionEntry.current(preview: preview)
        let chosen = [configuration.first, configuration.second].map { $0.flatMap { UUID(uuidString: $0.id) } }
        return ActionEntry(date: all.date, snapshot: all.snapshot,
                           presets: ActivityPreset.slots(from: all.presets, chosen: chosen), presetsDone: all.presetsDone)
    }
}

/// Replaces the separate Sleep and Activity widgets. Keeps the Activity widget's kind,
/// so an Activity widget already on the Home Screen turns into this one.
struct QuickLogWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.activity, intent: QuickLogConfigIntent.self, provider: QuickLogProvider()) { entry in
            QuickLogWidgetView(snapshot: entry.snapshot, presets: entry.presets, done: entry.presetsDone)
                .vitaWidgetStyle()
        }
        .configurationDisplayName("Quick log")
        .description("Sleep and walking this week against last week, and today's calories. One tap to log an activity, fix last night's sleep or dictate food.")
        .supportedFamilies([.systemMedium])
    }
}

/// The same five buttons as Quick log, in a small square. Shares its two-activities setting.
struct QuickLogMiniWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.quickLogMini, intent: QuickLogConfigIntent.self, provider: QuickLogProvider()) { entry in
            QuickLogMiniView(snapshot: entry.snapshot, presets: entry.presets, done: entry.presetsDone)
                .vitaWidgetStyle()
        }
        .configurationDisplayName("Quick log mini")
        .description("The smallest Quick log: fix last night's sleep, tap two usual activities or dictate food.")
        .supportedFamilies([.systemSmall])
    }
}

struct SummaryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VitaSummaryWidget", provider: ActionProvider()) { entry in
            SummaryWidgetView(snapshot: entry.snapshot)
                .vitaWidgetStyle()
        }
        .configurationDisplayName("Summary")
        .description("Last night, steps and food, with what to do next.")
        .supportedFamilies([.systemMedium])
    }
}

struct FoodWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.food, provider: ActionProvider()) { entry in
            FoodWidgetView(snapshot: entry.snapshot)
                .vitaWidgetStyle()
        }
        .configurationDisplayName("Food")
        .description("Today's calories and your week. Dictate what you ate.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: Lock screen

struct LockFoodWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.lockFood, provider: ActionProvider()) { entry in
            LockFoodView(snapshot: entry.snapshot, now: entry.date)
                .widgetURL(URL(string: "vita://log-food?record=1"))
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Food goal")
        .description("Today against your goal and your week. Tap to dictate.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct LockSleepEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let syncing: Bool
    let failed: Bool
}

struct LockSleepProvider: TimelineProvider {
    /// A sync that hasn't finished by now was cut off by iOS.
    private static let timeout: TimeInterval = 45

    func placeholder(in context: Context) -> LockSleepEntry {
        LockSleepEntry(date: .now, snapshot: .placeholder, syncing: false, failed: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (LockSleepEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockSleepEntry>) -> Void) {
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400)).addingTimeInterval(60)
        completion(Timeline(entries: entries(), policy: .after(min(midnight, .now.addingTimeInterval(30 * 60)))))
    }

    private func entries() -> [LockSleepEntry] {
        let snapshot = WidgetSnapshot.load() ?? .placeholder
        let now = Date.now
        if let started = SharedStore.widgetSyncStarted {
            let end = started.addingTimeInterval(Self.timeout)
            let cutOff = LockSleepEntry(date: max(end, now), snapshot: snapshot, syncing: false, failed: true)
            return end > now ? [LockSleepEntry(date: now, snapshot: snapshot, syncing: true, failed: false), cutOff] : [cutOff]
        }
        return [LockSleepEntry(date: now, snapshot: snapshot, syncing: false, failed: SharedStore.widgetSyncFailed)]
    }
}

struct LockSleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.lockSleep, provider: LockSleepProvider()) { entry in
            LockSleepView(snapshot: entry.snapshot, syncing: entry.syncing, failed: entry.failed, now: entry.date)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Sleep and sync")
        .description("Last night from your band. Sync without opening Vita.")
        .supportedFamilies([.accessoryRectangular])
    }
}

@main
struct VitaWidgetBundle: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        QuickLogWidget()
        QuickLogMiniWidget()
        FoodWidget()
        VitaScoreWidget()
        VitaWidget()
        LockFoodWidget()
        LockSleepWidget()
    }
}
