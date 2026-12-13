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
    let sleepHours: Double
    let sleepEdited: Bool
    let presets: [ActivityPreset]
    let foodPercent: Int

    static func current(preview: Bool = false) -> ActionEntry {
        let snapshot = preview ? .placeholder : (WidgetSnapshot.load() ?? .placeholder)
        let shown: (hours: Double, edited: Bool) = preview ? (snapshot.lastNight, false) : SharedStore.sleepShown(snapshot: snapshot)
        let presets = preview
            ? [ActivityPreset(kind: .run, minutes: 40, distanceKm: 7), ActivityPreset(kind: .gym, minutes: 30)]
            : SharedStore.activityPresets
        return ActionEntry(date: .now, snapshot: snapshot, sleepHours: shown.hours, sleepEdited: shown.edited, presets: presets,
                           foodPercent: preview ? 10 : SharedStore.foodPercent())
    }
}

struct ActionProvider: TimelineProvider {
    func placeholder(in context: Context) -> ActionEntry { .current(preview: true) }

    func getSnapshot(in context: Context, completion: @escaping (ActionEntry) -> Void) {
        completion(.current(preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ActionEntry>) -> Void) {
        completion(Timeline(entries: [.current()], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.sleep, provider: ActionProvider()) { entry in
            SleepWidgetView(snapshot: entry.snapshot, hours: entry.sleepHours, edited: entry.sleepEdited)
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("Sleep")
        .description("Last night and your week. Adjust by 30 min and save, without opening Vita.")
        .supportedFamilies([.systemMedium])
    }
}

struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.activity, provider: ActionProvider()) { entry in
            ActivityWidgetView(snapshot: entry.snapshot, presets: entry.presets)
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
            FoodWidgetView(snapshot: entry.snapshot, percent: entry.foodPercent)
                .containerBackground(.white, for: .widget)
        }
        .configurationDisplayName("Food")
        .description("Today counts as your usual day. Nudge it −10% or +10%, or say what you ate.")
        .supportedFamilies([.systemMedium])
    }
}

@main
struct VitaWidgetBundle: WidgetBundle {
    var body: some Widget {
        SleepWidget()
        ActivityWidget()
        FoodWidget()
        VitaScoreWidget()
        VitaWidget()
    }
}
