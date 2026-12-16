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
    /// Tighter padding and type, for a row of five.
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 3 : 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: compact ? 10 : 11, weight: .bold)) }
            Text(text).font(.system(size: compact ? 12 : 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(filled ? .white : color)
        .padding(.horizontal, compact ? 6 : 10)
        .frame(maxWidth: .infinity)
        .frame(height: 30)
        .background(Capsule().fill(filled ? color : color.opacity(0.12)))
    }
}

// MARK: Quick log

/// Medium widget that replaces the separate Sleep and Activity widgets. Top: last night's sleep and today's walking with this week's averages,
/// each average against last week at the same point (Thursday 6 pm vs last Thursday 6 pm), and today's food calories
/// against the plan, which nudges you to log when nothing is in yet. Bottom: one row of buttons:
/// your two usual activities, −30 / +30 min for last night's sleep and the mic to dictate food.
struct QuickLogWidgetView: View {
    var snapshot: WidgetSnapshot
    var presets: [ActivityPreset]
    /// Usual activities already logged today: their button shows as done.
    var done: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                column("Sleep", symbol: "moon.fill", color: Palette.sleep,
                       value: snapshot.lastNight > 0 ? formatHM(hours: snapshot.lastNight) : "–",
                       detail: snapshot.sleepWeekAvg.map { "last night · \(formatHM(hours: $0)) avg" } ?? "last night",
                       delta: snapshot.sleepWeekDelta.map { Delta(value: $0 * 60, text: formatHM(minutes: Int(abs($0 * 60).rounded()))) })
                column("Walking", symbol: "figure.walk", color: Palette.steps,
                       value: formatKm(snapshot.walkedKm),
                       detail: "today · \(snapshot.walkWeekAvgKm.formatted(.number.precision(.fractionLength(1)))) avg/day",
                       delta: snapshot.walkWeekDeltaKm.map { Delta(value: $0 * 1000 / 50, text: formatKm(abs($0))) })
                food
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

    private var buttons: some View {
        HStack(spacing: 5) {
            if presets.isEmpty {
                Text("Add your usual activities in Vita → You.")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(presets.prefix(2)) { preset in
                    let isDone = done.contains(preset.id)
                    Button(intent: ToggleActivityIntent(presetID: preset.id.uuidString)) {
                        Pill(text: preset.pillTitle, symbol: isDone ? "checkmark" : preset.kind.symbol,
                             filled: isDone, color: Palette.steps, compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.title)
                }
            }
            Button(intent: AdjustSleepIntent(minutes: -30)) {
                Pill(text: "−30", symbol: "moon.fill", color: Palette.sleep, compact: true)
            }
            .buttonStyle(.plain)
            .frame(width: 56)
            .accessibilityLabel("Slept 30 minutes less last night")
            Button(intent: AdjustSleepIntent(minutes: 30)) {
                Pill(text: "+30", symbol: "moon.fill", color: Palette.sleep, compact: true)
            }
            .buttonStyle(.plain)
            .frame(width: 56)
            .accessibilityLabel("Slept 30 minutes more last night")
            Link(destination: URL(string: "vita://log-food")!) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Palette.food))
            }
            .accessibilityLabel("Dictate what you ate")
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

// MARK: My dishes

/// Large widget: up to three meal columns of your dishes. Tap a dish to log it (tap again to remove it).
struct DishesWidgetView: View {
    var snapshot: WidgetSnapshot
    var columns: [DishColumn]
    /// "dishID|meal" logged today.
    var done: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("My dishes", systemImage: "fork.knife")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.food)
                Spacer()
                Text("\(snapshot.calories.formatted()) / \(snapshot.calorieGoal.formatted()) kcal")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Palette.secondary)
                Link(destination: URL(string: "vita://log-food")!) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Palette.food))
                }
                .accessibilityLabel("Dictate what you ate")
            }
            if columns.allSatisfy({ $0.dishes.isEmpty }) {
                Spacer()
                Text("Add the dishes you eat most in Vita → You → My dishes. They'll show up here, one tap to log.")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(columns) { column in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(column.meal.title, systemImage: column.meal.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Palette.secondary)
                                .lineLimit(1)
                            ForEach(column.dishes.prefix(5)) { dish in
                                DishButton(dish: dish, meal: column.meal,
                                           done: done.contains(SharedStore.dishKey(dish.id, column.meal)))
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }
}

private struct DishButton: View {
    var dish: Dish
    var meal: MealType
    var done: Bool

    var body: some View {
        Button(intent: ToggleDishIntent(dishID: dish.id.uuidString, meal: meal.rawValue)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(dish.widgetName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 3) {
                    if done { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                    Text("\(dish.calories) kcal").font(.system(size: 10, weight: .medium))
                }
                .opacity(done ? 1 : 0.75)
            }
            .foregroundStyle(done ? Color.white : Palette.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(done ? Palette.food : Palette.food.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}
