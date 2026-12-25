import SwiftUI

/// Walking hour by hour with the day's workouts over it, and your two usual activities.
struct ActivitySection: View {
    @Environment(AppState.self) private var state
    var day: Date
    var onWorkout: () -> Void

    private struct Request: Equatable {
        var day: Date
        var walked: Int
    }

    var body: some View {
        let presets = Array(state.activityPresets.prefix(2))
        let walked = Int(state.walkHistory.first { Calendar.current.isDate($0.date, inSameDayAs: day) }?.value ?? 0)
        let minutes = state.workoutMinutes(on: day)
        HomeSection(title: "Activity", note: minutes > 0 ? "\(minutes) min workout" : "") {
            HomeValue(value: formatMeters(walked), goal: "of \(formatMeters(state.plan.walkMeters))")
            WalkChart(day: day, hours: state.hourlyWalk[Calendar.current.startOfDay(for: day)] ?? [],
                      workouts: state.workouts(on: day))
            HStack(spacing: 8) {
                if presets.isEmpty {
                    CardButton(text: "Log workout", symbol: "plus", color: Palette.steps, action: onWorkout)
                } else {
                    ForEach(presets) { preset in
                        let done = state.presetDone(preset, on: day)
                        CardButton(text: preset.shortTitle, symbol: done ? "checkmark" : "plus",
                                   color: Palette.steps, filled: done) {
                            state.togglePreset(preset, on: day)
                        }
                        .accessibilityLabel(preset.title)
                        .accessibilityValue(done ? "Done" : "Not done")
                    }
                }
            }
        }
        // Again whenever the day's total moves.
        .task(id: Request(day: day, walked: walked)) { await state.loadHourlyWalk(for: day) }
    }
}
