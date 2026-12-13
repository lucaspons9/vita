import AppIntents
import SwiftUI

/// "7h 30m"
func formatHM(hours: Double) -> String { formatHM(minutes: Int((hours * 60).rounded())) }

func formatHM(minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) min" }
    return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
}

/// Tiny label above a row of widget buttons, saying what they do.
private struct Caption: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Palette.secondary)
            .padding(.bottom, 4)
    }
}

/// Small pill button used on the interactive widgets.
private struct Pill: View {
    var text: String
    var symbol: String? = nil
    var filled = false
    var color: Color = Palette.ink

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
            Text(text).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(filled ? .white : color)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .background(Capsule().fill(filled ? color : color.opacity(0.12)))
    }
}

// MARK: Sleep

/// Medium widget: last night, the week's nights, and −30 / +30 that change last night right away.
struct SleepWidgetView: View {
    var snapshot: WidgetSnapshot

    private var status: String {
        switch snapshot.sleepSource {
        case .saved: return "Adjusted by you"
        case .measured: return "From Apple Health"
        case .assumed: return "Your usual night"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Label("Last night", systemImage: "moon.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.sleep)
                Text(formatHM(hours: snapshot.lastNight))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, 2)
                Text(status)
                    .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Caption(text: "Adjust last night")
                HStack(spacing: 6) {
                    Button(intent: AdjustSleepIntent(minutes: -30)) { Pill(text: "−30 min", color: Palette.sleep) }
                        .buttonStyle(.plain)
                    Button(intent: AdjustSleepIntent(minutes: 30)) { Pill(text: "+30 min", color: Palette.sleep) }
                        .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            SleepWeekBars(nights: snapshot.sleepWeek.isEmpty ? [snapshot.lastNight] : snapshot.sleepWeek,
                          goal: snapshot.sleepGoal)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
        .foregroundStyle(Palette.ink)
    }
}

/// Seven thin bars, last night highlighted, with a dashed goal line.
private struct SleepWeekBars: View {
    var nights: [Double]
    var goal: Double
    private let height: CGFloat = 88
    private let top: Double = 10

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(nights.enumerated()), id: \.offset) { i, h in
                    let last = i == nights.count - 1
                    Capsule()
                        .fill(last ? Palette.sleep : Palette.sleep.opacity(h >= goal - 0.25 ? 0.55 : 0.25))
                        .frame(height: max(CGFloat(min(h, top) / top) * height, 4))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: height, alignment: .bottom)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Palette.secondary.opacity(0.5))
                    .frame(height: 1)
                    .offset(y: -CGFloat(min(goal, top) / top) * height)
            }
            HStack(spacing: 5) {
                ForEach(Array(dayLetters.enumerated()), id: \.offset) { i, letter in
                    Text(letter)
                        .font(.system(size: 9, weight: i == dayLetters.count - 1 ? .bold : .regular))
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// Weekday letter of each morning, ending today.
    private var dayLetters: [String] {
        let cal = Calendar.current
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        return (0..<nights.count).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: .now) ?? .now
            return symbols[cal.component(.weekday, from: day) - 1]
        }
    }
}

// MARK: Activity

/// Medium widget: steps today, workouts this week, and one-tap default activities.
struct ActivityWidgetView: View {
    var snapshot: WidgetSnapshot
    var presets: [ActivityPreset]
    /// Usual activities already logged today: their button shows as done.
    var done: Set<UUID> = []

    private var lastToday: String? {
        guard let name = snapshot.lastActivity, let at = snapshot.lastActivityAt,
              Calendar.current.isDateInToday(at) else { return nil }
        return "\(name) · \(at.formatted(date: .omitted, time: .shortened))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Walking", systemImage: "figure.walk")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.steps)
                    Text(snapshot.steps.formatted())
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                    Bar(progress: snapshot.stepProgress, color: Palette.steps)
                    Text("of \(snapshot.stepGoal.formatted()) steps")
                        .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Label("This week", systemImage: "dumbbell.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.steps)
                    Text(formatHM(minutes: snapshot.weekWorkoutMinutes))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Bar(progress: snapshot.weekWorkoutGoal > 0
                        ? min(Double(snapshot.weekWorkoutMinutes) / Double(snapshot.weekWorkoutGoal), 1) : 0,
                        color: Palette.steps)
                    Text(lastToday.map { "✓ \($0)" } ?? "of \(formatHM(minutes: snapshot.weekWorkoutGoal)) goal")
                        .font(.system(size: 11, weight: lastToday == nil ? .regular : .semibold))
                        .foregroundStyle(lastToday == nil ? Palette.secondary : Palette.steps)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            if presets.isEmpty {
                Text("Add your usual activities in Vita → You to log them from here.")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    .lineLimit(2)
            } else {
                Caption(text: "Done today? Tap to log")
                HStack(spacing: 8) {
                    ForEach(presets.prefix(2)) { preset in
                        let isDone = done.contains(preset.id)
                        Button(intent: ToggleActivityIntent(presetID: preset.id.uuidString)) {
                            Pill(text: preset.title, symbol: isDone ? "checkmark" : preset.kind.symbol,
                                 filled: isDone, color: Palette.steps)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }
}

private struct Bar: View {
    var progress: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.15))
                Capsule().fill(color).frame(width: max(geo.size.width * min(max(progress, 0), 1), 6))
            }
        }
        .frame(height: 6)
        .padding(.vertical, 3)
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
