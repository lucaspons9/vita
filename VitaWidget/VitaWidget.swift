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
            Text("\(max(s.calorieGoal - s.calories, 0)) kcal left · \(s.steps.formatted()) steps")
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
                        stat("figure.walk", s.steps.formatted(), Palette.steps)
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
            RingView(progress: s.stepProgress, color: Palette.steps, lineWidth: 11).padding(14)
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
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Food, steps and sleep at a glance, plus what to do next.")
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
                .containerBackground(.white, for: .widget)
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

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.sleep, provider: ActionProvider()) { entry in
            SleepWidgetView(snapshot: entry.snapshot)
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("Sleep")
        .description("Last night and your week. −30 / +30 min changes last night right away.")
        .supportedFamilies([.systemMedium])
    }
}

struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.activity, provider: ActionProvider()) { entry in
            ActivityWidgetView(snapshot: entry.snapshot, presets: entry.presets, done: entry.presetsDone)
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("Activity")
        .description("Steps today, workouts this week, and your usual activities in one tap.")
        .supportedFamilies([.systemMedium])
    }
}

struct FoodWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.food, provider: ActionProvider()) { entry in
            FoodWidgetView(snapshot: entry.snapshot)
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("Food")
        .description("Today's calories and your week. Dictate what you ate.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: My dishes (configurable)

struct DishEntity: AppEntity {
    var id: String
    var name: String
    var meal: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Dish"
    static var defaultQuery = DishQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(MealType(rawValue: meal)?.title ?? meal)")
    }

    init(_ dish: Dish) {
        id = dish.id.uuidString
        name = dish.name
        meal = dish.meal.rawValue
    }
}

struct DishQuery: EntityQuery {
    private var all: [DishEntity] {
        SharedStore.dishes
            .sorted { (MealType.allCases.firstIndex(of: $0.meal) ?? 0, $0.name) < (MealType.allCases.firstIndex(of: $1.meal) ?? 0, $1.name) }
            .map(DishEntity.init)
    }

    func entities(for identifiers: [DishEntity.ID]) async throws -> [DishEntity] {
        all.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [DishEntity] { all }
}

/// Long-press → Edit Widget: which meals to show, and which dishes in each (up to 5; empty = your first five).
struct DishesConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "My dishes"
    static var description = IntentDescription("Choose the meals and dishes to show.")

    @Parameter(title: "Show breakfast", default: true) var showBreakfast: Bool
    @Parameter(title: "Breakfast dishes") var breakfast: [DishEntity]?
    @Parameter(title: "Show lunch", default: true) var showLunch: Bool
    @Parameter(title: "Lunch dishes") var lunch: [DishEntity]?
    @Parameter(title: "Show dinner", default: true) var showDinner: Bool
    @Parameter(title: "Dinner dishes") var dinner: [DishEntity]?

    init() {}

    func columns(from dishes: [Dish]) -> [DishColumn] {
        let byID = Dictionary(dishes.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
        let setup: [(MealType, Bool, [DishEntity]?)] = [(.breakfast, showBreakfast, breakfast), (.lunch, showLunch, lunch), (.dinner, showDinner, dinner)]
        return setup.filter { $0.1 }.map { meal, _, chosen in
            let picked = (chosen ?? []).compactMap { byID[$0.id] }
            return DishColumn(meal: meal, dishes: Array((picked.isEmpty ? dishes.filter { $0.meal == meal } : picked).prefix(5)))
        }
    }
}

struct DishesEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let columns: [DishColumn]
    let done: Set<String>
}

struct DishesProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DishesEntry {
        let sample = [Dish(name: "Ham and cheese sandwich", meal: .breakfast, calories: 420),
                      Dish(name: "Chicken, rice and salad", meal: .lunch, calories: 650),
                      Dish(name: "Salmon with potatoes", meal: .dinner, calories: 620)]
        return DishesEntry(date: .now, snapshot: .placeholder,
                           columns: [.breakfast, .lunch, .dinner].map { m in DishColumn(meal: m, dishes: sample.filter { $0.meal == m }) },
                           done: [])
    }

    func snapshot(for configuration: DishesConfiguration, in context: Context) async -> DishesEntry {
        context.isPreview && SharedStore.dishes.isEmpty ? placeholder(in: context) : entry(configuration)
    }

    func timeline(for configuration: DishesConfiguration, in context: Context) async -> Timeline<DishesEntry> {
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400)).addingTimeInterval(60)
        return Timeline(entries: [entry(configuration)], policy: .after(min(midnight, .now.addingTimeInterval(30 * 60))))
    }

    private func entry(_ configuration: DishesConfiguration) -> DishesEntry {
        DishesEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .placeholder,
                    columns: configuration.columns(from: SharedStore.dishes), done: SharedStore.dishesDoneToday())
    }
}

struct DishesWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.dishes, intent: DishesConfiguration.self, provider: DishesProvider()) { entry in
            DishesWidgetView(snapshot: entry.snapshot, columns: entry.columns, done: entry.done)
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("My dishes")
        .description("Your usual dishes by meal. Tap to log, tap again to remove. Edit the widget to pick meals and dishes.")
        .supportedFamilies([.systemLarge])
    }
}

@main
struct VitaWidgetBundle: WidgetBundle {
    var body: some Widget {
        SleepWidget()
        ActivityWidget()
        FoodWidget()
        DishesWidget()
        VitaScoreWidget()
        VitaWidget()
    }
}
