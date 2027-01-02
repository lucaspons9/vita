import SwiftUI

/// Top of Home: Recovery, Activity and Food as circles, and a short word from the coach. Without the band there is
/// no Recovery.
struct HomeHero: View {
    @Environment(AppState.self) private var state
    var day: Date
    /// Gets the two lines, so the coach opens having said them.
    var onCoach: (String) -> Void

    var body: some View {
        let recovery = state.recovery(on: day)
        let activity = state.activity(on: day)
        let meals = state.meals(on: day)
        let plan = state.plan
        let kcal = meals.reduce(0) { $0 + $1.calories }
        let slept = state.sleepSource(for: day) == .assumed ? 0 : state.sleepHours(for: day)
        let message = HomeMessage(.init(
            isToday: Calendar.current.isDateInToday(day),
            hour: Calendar.current.component(.hour, from: .now),
            recovery: recovery?.level, recoveryFactor: recovery?.factor,
            sleepHours: slept, sleepGoal: plan.sleepHours,
            steps: activity.steps, stepGoal: plan.stepGoal,
            calories: kcal, calorieGoal: plan.calories,
            protein: meals.reduce(0) { $0 + $1.protein }, proteinGoal: plan.protein,
            meals: meals.count, workoutMinutes: state.workoutMinutes(on: day)))

        let said = [message.good, message.next].compactMap { $0 }.map { "\($0)." }.joined(separator: "\n")

        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                if state.bandPaired {
                    // Recovery comes from the heart signals and the night, so it opens Body.
                    NavigationLink { BodyDetailView(day: day) } label: {
                        ring("Last night", value: recovery?.score.map { "\($0)" } ?? "–", unit: "/ 100",
                             note: recoveryNote(recovery),
                             progress: Double(recovery?.score ?? 0) / 100, color: Self.color(recovery?.level))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint("Shows Body details")
                    .accessibilityIdentifier("hero-recovery")
                }
                NavigationLink { ActivityDetailView(day: day) } label: {
                    ring("Activity", value: activity.steps.map { $0.formatted() } ?? "–", unit: "steps",
                         note: "of \(plan.stepGoal.formatted())",
                         progress: Double(activity.steps ?? 0) / Double(max(plan.stepGoal, 1)), color: Palette.steps)
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint("Shows Activity details")
                .accessibilityIdentifier("hero-activity")
                NavigationLink { FoodDetailView(day: day) } label: {
                    let focus = state.profile.foodFocus
                    let eaten = focus.value(of: meals)
                    ring("Food", value: eaten.formatted(), unit: focus.longUnit, note: "of \(focus.goal(in: plan).formatted())",
                         progress: Double(eaten) / Double(max(focus.goal(in: plan), 1)), color: focus.color)
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint("Shows Food details")
                .accessibilityIdentifier("hero-food")
            }
            Button { onCoach(said) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let good = message.good { line(good, symbol: "checkmark.circle.fill", color: Palette.steps) }
                        if let next = message.next { line(next, symbol: "arrow.right.circle.fill", color: Palette.ink) }
                        if message.good == nil, message.next == nil { line("Ask your coach", symbol: "bubble.fill", color: Palette.ink) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .accessibilityHidden(true)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.homeBackground))
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Opens your coach")
            .accessibilityIdentifier("hero-coach")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24).fill(Palette.homeCard))
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture { onCoach(said) }
    }

    static func color(_ level: Recovery.Level?) -> Color {
        switch level {
        case .low: Palette.protein
        case .fair: Palette.carbs
        case .good, .great: Palette.steps
        case nil: Palette.secondary
        }
    }

    private func recoveryNote(_ recovery: Recovery?) -> String {
        guard let recovery else { return "No night" }
        if let level = recovery.level { return level.title }
        let nights = Recovery.nightsForScore - recovery.earlierNights
        return nights > 0 ? "In \(nights) night\(nights == 1 ? "" : "s")" : "No reading"
    }

    private func ring(_ title: String, value: String, unit: String, note: String, progress: Double, color: Color) -> some View {
        VStack(spacing: 8) {
            ZStack {
                RingView(progress: progress, color: color, lineWidth: 8)
                VStack(spacing: 0) {
                    Text(value)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(unit)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
            }
            .frame(width: 92, height: 92)
            VStack(spacing: 1) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(note).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value) \(unit), \(note)")
    }

    private func line(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.leading)
        }
    }
}
