import AppIntents
import SwiftUI

/// "7h 30m"
func formatHM(hours: Double) -> String { formatHM(minutes: Int((hours * 60).rounded())) }

func formatHM(minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) min" }
    return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
}

/// Small pill button used on the interactive widgets.
private struct Pill: View {
    var text: String
    var symbol: String? = nil
    var filled = false
    var color: Color = Palette.ink
    /// Opacity of the tinted fill (when not `filled`).
    var tint: Double = 0.12
    /// Tighter padding and type, for a crowded row.
    var compact = false
    var height: CGFloat = 30

    var body: some View {
        HStack(spacing: compact ? 3 : 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: compact ? 10 : 11, weight: .bold)) }
            Text(text).font(.system(size: compact ? 12 : 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(filled ? .white : color)
        .padding(.horizontal, compact ? 6 : 10)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Capsule().fill(filled ? color : color.opacity(tint)))
    }
}

// MARK: Quick log

/// Medium widget that replaces the separate Sleep and Activity widgets. Top: last night's sleep and today's walking with this week's averages,
/// each average against last week at the same point (Thursday 6 pm vs last Thursday 6 pm), and today's food calories
/// against the plan, which nudges you to log when nothing is in yet. Bottom: one row of buttons, in the same order
/// as the columns: −30 / +30 min for last night's sleep, your two usual activities and the mic to dictate food.
struct QuickLogWidgetView: View {
    var snapshot: WidgetSnapshot
    var presets: [ActivityPreset]
    /// Usual activities already logged today: their button shows as done.
    var done: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                column("Sleep", symbol: "moon.fill", color: Palette.sleep,
                       value: snapshot.lastNight > 0 ? formatHM(hours: snapshot.lastNight) : "–",
                       detail: snapshot.sleepWeekAvg.map { "last night · \(formatHM(hours: $0)) avg" } ?? "last night",
                       delta: snapshot.sleepWeekDelta.map { Delta(value: $0 * 60, text: formatHM(minutes: Int(abs($0 * 60).rounded()))) })
                    .padding(.trailing, 10)
                column("Walking", symbol: "figure.walk", color: Palette.steps,
                       value: formatKm(snapshot.walkedKm),
                       detail: "today · \(snapshot.walkWeekAvgKm.formatted(.number.precision(.fractionLength(1)))) avg/day",
                       delta: snapshot.walkWeekDeltaKm.map { Delta(value: $0 * 1000 / 50, text: formatKm(abs($0))) })
                    .padding(.horizontal, 10)
                    .overlay(alignment: .leading) { FadingDivider() }
                food
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { FadingDivider() }
            }
            Spacer(minLength: 6)
            buttons
        }
        .foregroundStyle(Palette.ink)
    }

    /// A change against last week. `value` is scaled so that under 0.5 either way reads "same as last wk"
    /// (half a minute of sleep or sport, 25 m a day of walking).
    private struct Delta {
        var value: Double
        var text: String
    }

    private func column(_ title: String, symbol: String, color: Color, value: String, detail: String, delta: Delta?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(detail)
                .font(.system(size: 10.5)).foregroundStyle(Palette.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            if let delta {
                deltaLine(delta).padding(.top, 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Today's calories against the plan. With nothing logged the last line asks for it, in the food colour.
    private var food: some View {
        let meals = snapshot.mealsLoggedToday
        return VStack(alignment: .leading, spacing: 1) {
            Label("Food", systemImage: "fork.knife")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.food)
                .lineLimit(1)
            Text(snapshot.caloriesLoggedToday.formatted())
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(meals == 0 ? Palette.secondary : Palette.ink)
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
            Text("of \(snapshot.calorieGoal.formatted()) kcal today")
                .font(.system(size: 10.5)).foregroundStyle(Palette.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Group {
                if meals == 0 {
                    Text("Nothing logged yet").fontWeight(.semibold).foregroundStyle(Palette.food)
                } else {
                    Text(meals == 1 ? "1 meal logged" : "\(meals) meals logged").foregroundStyle(Palette.secondary)
                }
            }
            .font(.system(size: 10.5))
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.top, 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Quiet on purpose: grey text, only the thin arrow tinted.
    private func deltaLine(_ delta: Delta) -> some View {
        let same = abs(delta.value) < 0.5
        return HStack(spacing: 2) {
            if same {
                Text("same as last wk")
            } else {
                Image(systemName: delta.value > 0 ? "arrow.up" : "arrow.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(delta.value > 0 ? Palette.steps : Palette.protein)
                Text(delta.text).fontWeight(.semibold).foregroundStyle(Palette.ink.opacity(0.75))
                Text("vs last wk")
            }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(Palette.secondary)
        .lineLimit(1).minimumScaleFactor(0.75)
    }

    private static let buttonHeight: CGFloat = 34

    /// Same order as the columns above: sleep, activity, food.
    private var buttons: some View {
        HStack(spacing: 5) {
            sleepStepper
            ForEach(presets.prefix(2)) { preset in
                let isDone = done.contains(preset.id)
                Button(intent: ToggleActivityIntent(presetID: preset.id.uuidString)) {
                    Pill(text: preset.pillTitle, symbol: isDone ? "checkmark" : preset.kind.symbol,
                         filled: isDone, color: Palette.steps, tint: 0.17, compact: true, height: Self.buttonHeight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.title)
            }
            ForEach(min(presets.count, 2)..<2, id: \.self) { _ in addActivity }
            Link(destination: URL(string: "vita://log-food")!) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: Self.buttonHeight)
                    .background(Capsule().fill(Palette.food))
            }
            .accessibilityLabel("Dictate what you ate")
        }
    }

    /// An empty activity slot: opens Vita on the new activity sheet.
    private var addActivity: some View {
        Link(destination: URL(string: "vita://add-activity")!) {
            HStack(spacing: 3) {
                Image(systemName: "plus").font(.system(size: 10, weight: .bold))
                Text("Activity").font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(Palette.steps)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: Self.buttonHeight)
            .background(Capsule().fill(Palette.steps.opacity(0.07)))
            .overlay(Capsule().strokeBorder(Palette.steps.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3.5, 3])))
        }
        .accessibilityLabel("Add a usual activity")
    }

    /// −30 and +30 as the two halves of one capsule, with a thin line between them.
    private var sleepStepper: some View {
        HStack(spacing: 0) {
            sleepButton(-30, text: "−30", label: "Slept 30 minutes less last night")
            sleepButton(30, text: "+30", label: "Slept 30 minutes more last night")
        }
        .frame(width: 104)
        .background(Capsule().fill(Palette.sleep.opacity(0.17)))
        .overlay {
            Capsule()
                .fill(Palette.sleep.opacity(0.35))
                .frame(width: 1, height: 18)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func sleepButton(_ minutes: Int, text: String, label: String) -> some View {
        Button(intent: AdjustSleepIntent(minutes: minutes)) {
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.sleep)
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity)
                .frame(height: Self.buttonHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: Quick log (small)

/// The smallest Quick log: the same five buttons in a square. Top, last night's sleep, so −30 / +30 show their effect;
/// then the sleep stepper, your two usual activities side by side, and the mic across the bottom.
struct QuickLogMiniView: View {
    var snapshot: WidgetSnapshot
    var presets: [ActivityPreset]
    var done: Set<UUID> = []

    private static let h: CGFloat = 28

    var body: some View {
        VStack(spacing: 5) {
            header
            sleepStepper
            HStack(spacing: 5) {
                ForEach(0..<2, id: \.self) { i in
                    if i < presets.count { activity(presets[i]) } else { addActivity }
                }
            }
            mic
        }
        .foregroundStyle(Palette.ink)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Image(systemName: "moon.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.sleep)
            Text(snapshot.lastNight > 0 ? formatHM(hours: snapshot.lastNight) : "–")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last night's sleep \(snapshot.lastNight > 0 ? formatHM(hours: snapshot.lastNight) : "not recorded")")
    }

    private var sleepStepper: some View {
        HStack(spacing: 0) {
            stepButton(-30, text: "−30", label: "Slept 30 minutes less last night")
            stepButton(30, text: "+30", label: "Slept 30 minutes more last night")
        }
        .background(Capsule().fill(Palette.sleep.opacity(0.17)))
        .overlay {
            Capsule().fill(Palette.sleep.opacity(0.35)).frame(width: 1, height: 16)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func stepButton(_ minutes: Int, text: String, label: String) -> some View {
        Button(intent: AdjustSleepIntent(minutes: minutes)) {
            Text(text)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.sleep)
                .frame(maxWidth: .infinity).frame(height: Self.h)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func activity(_ preset: ActivityPreset) -> some View {
        let isDone = done.contains(preset.id)
        return Button(intent: ToggleActivityIntent(presetID: preset.id.uuidString)) {
            Pill(text: shortTitle(preset), symbol: isDone ? "checkmark" : preset.kind.symbol,
                 filled: isDone, color: Palette.steps, tint: 0.17, compact: true, height: Self.h)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.title)
    }

    /// Half the width is all there is: "Run", "Gym", or the name you gave it when that is short.
    private func shortTitle(_ preset: ActivityPreset) -> String {
        let name = preset.name.trimmingCharacters(in: .whitespaces)
        return !name.isEmpty && name.count <= 7 ? name : preset.kind.title
    }

    private var addActivity: some View {
        Link(destination: URL(string: "vita://add-activity")!) {
            Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                .foregroundStyle(Palette.steps)
                .frame(maxWidth: .infinity).frame(height: Self.h)
                .background(Capsule().fill(Palette.steps.opacity(0.07)))
                .overlay(Capsule().strokeBorder(Palette.steps.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3.5, 3])))
        }
        .accessibilityLabel("Add a usual activity")
    }

    private var mic: some View {
        Link(destination: URL(string: "vita://log-food")!) {
            HStack(spacing: 5) {
                Image(systemName: "mic.fill").font(.system(size: 12, weight: .bold))
                Text("Log food").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Palette.food)
            .frame(maxWidth: .infinity).frame(height: Self.h)
            .background(Capsule().fill(Palette.food.opacity(0.17)))
        }
        .accessibilityLabel("Dictate what you ate")
    }
}

/// Thin vertical line between columns, fading out at both ends.
private struct FadingDivider: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0),
                               .init(color: Palette.ink.opacity(0.14), location: 0.25),
                               .init(color: Palette.ink.opacity(0.14), location: 0.75),
                               .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(width: 1)
            .padding(.vertical, 2)
    }
}

// MARK: Summary

/// Home's top card on the Home Screen: last night, steps and food as rings, then the coach's two lines.
struct SummaryWidgetView: View {
    var snapshot: WidgetSnapshot

    /// A snapshot from an earlier day shows dashes, never yesterday's numbers as today's.
    private var summary: WidgetSnapshot.Summary? {
        Calendar.current.isDateInToday(snapshot.updatedAt) ? snapshot.summary : nil
    }

    var body: some View {
        let s = summary
        let kcal = snapshot.caloriesLoggedToday
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                if snapshot.summary?.bandPaired ?? true {
                    ring("Last night", value: s?.nightScore.map(String.init) ?? "–", unit: "/ 100",
                         note: s?.nightNote ?? "Open Vita",
                         progress: Double(s?.nightScore ?? 0) / 100, color: nightColor(s?.nightLevel))
                }
                ring("Activity", value: s?.steps.map { $0.formatted() } ?? "–", unit: "steps",
                     note: "of \((snapshot.summary?.stepGoal ?? 0).formatted())",
                     progress: Double(s?.steps ?? 0) / Double(max(s?.stepGoal ?? 1, 1)), color: Palette.steps)
                ring("Food", value: kcal.formatted(), unit: "kcal", note: "of \(snapshot.calorieGoal.formatted())",
                     progress: Double(kcal) / Double(max(snapshot.calorieGoal, 1)), color: Palette.food)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let good = s?.good { line(good, symbol: "checkmark.circle.fill", color: Palette.steps) }
                if let next = s?.next { line(next, symbol: "arrow.right.circle.fill", color: Palette.ink) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .foregroundStyle(Palette.ink)
    }

    private func nightColor(_ level: String?) -> Color {
        switch level {
        case "low": Palette.protein
        case "fair": Palette.carbs
        case "good", "great": Palette.steps
        default: Palette.secondary
        }
    }

    private func ring(_ title: String, value: String, unit: String, note: String, progress: Double, color: Color) -> some View {
        VStack(spacing: 4) {
            ZStack {
                RingView(progress: progress, color: color, lineWidth: 6)
                VStack(spacing: -1) {
                    Text(value)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(unit).font(.system(size: 9, weight: .medium)).foregroundStyle(Palette.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
            }
            .frame(width: 66, height: 66)
            .padding(.top, 3)
            VStack(spacing: 0) {
                Text(title).font(.system(size: 11, weight: .semibold))
                Text(note).font(.system(size: 10)).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value) \(unit), \(note)")
    }

    private func line(_ text: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

// MARK: Food

/// Medium widget: today's food against your plan, the week, and Dictate (opens the app to the mic).
struct FoodWidgetView: View {
    var snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Label("Food today", systemImage: "fork.knife")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.food)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(snapshot.calories.formatted())
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text("kcal").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
                    }
                    .padding(.top, 2)
                    Text("of \(snapshot.calorieGoal.formatted()) · \(snapshot.mealsToday == 1 ? "1 meal" : "\(snapshot.mealsToday) meals")")
                        .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FoodWeekBars(days: week, goal: snapshot.calorieGoal)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
            Spacer(minLength: 0)
            Link(destination: URL(string: "vita://log-food")!) {
                Pill(text: "Dictate what you ate", symbol: "mic.fill", filled: true, color: Palette.food)
            }
        }
        .foregroundStyle(Palette.ink)
    }

    private var week: [Int] {
        var w = snapshot.foodWeek.isEmpty ? [snapshot.calories] : snapshot.foodWeek
        w[w.count - 1] = snapshot.calories
        return w
    }
}

/// Seven bars of daily calories; within 10% of the goal is full colour.
private struct FoodWeekBars: View {
    var days: [Int]
    var goal: Int
    private let height: CGFloat = 52

    var body: some View {
        let top = Double(max(days.max() ?? 0, goal)) * 1.1
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, kcal in
                let onTarget = goal > 0 && abs(Double(kcal) / Double(goal) - 1) <= 0.1
                Capsule()
                    .fill(Palette.food.opacity(i == days.count - 1 ? 1 : (onTarget ? 0.55 : 0.25)))
                    .frame(height: max(CGFloat(Double(kcal) / max(top, 1)) * height, 4))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height, alignment: .bottom)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.secondary.opacity(0.5))
                .frame(height: 1)
                .offset(y: -CGFloat(Double(goal) / max(top, 1)) * height)
        }
    }
}

