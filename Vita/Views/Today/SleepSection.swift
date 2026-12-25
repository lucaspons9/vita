import SwiftUI

/// The night in stages when the band recorded it. Without the band, or once you've corrected the night, just the hours
/// with −30 / +30.
struct SleepSection: View {
    @Environment(AppState.self) private var state
    var day: Date
    @State private var editing = false

    var body: some View {
        let night = state.band.night(endingOn: day)
        let edited = state.sleepLog(for: day) != nil
        let goal = "of \(Coach.formatHours(state.plan.sleepHours))"
        HomeSection(title: "Sleep", note: note(hasNight: night != nil)) {
            if let night, !edited {
                HStack {
                    HomeValue(value: Coach.formatHours(night.asleepHours), goal: goal)
                    Spacer()
                    Button("Edit") { editing = true }
                        .font(.system(size: 15, weight: .semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .padding(.vertical, -6)
                        .accessibilityLabel("Edit sleep")
                }
                NightChart(night: night)
            } else {
                let known = state.sleepHours(for: day)
                HomeValue(value: Coach.formatHours(known > 0 ? known : state.usualSleepHours), goal: goal)
                HStack(spacing: 8) {
                    CardButton(text: "30 min", symbol: "minus", color: Palette.sleep) { state.adjustSleep(on: day, by: -30) }
                        .accessibilityLabel("30 minutes less sleep")
                    CardButton(text: "30 min", symbol: "plus", color: Palette.sleep) { state.adjustSleep(on: day, by: 30) }
                        .accessibilityLabel("30 minutes more sleep")
                }
                if night != nil {
                    CardButton(text: "Back to the band's night", color: Palette.sleep) { state.clearSleepLog(for: day) }
                }
            }
        }
        .sheet(isPresented: $editing) { SleepCheckInSheet(day: day).sleepSheetStyle() }
    }

    private func note(hasNight: Bool) -> String {
        switch state.sleepSource(for: day) {
        case .saved: "Adjusted"
        case .assumed where !hasNight: "Your usual"
        default: state.band.usualSleepHours(before: day).map { "Usually \(Coach.formatHours($0))" } ?? ""
        }
    }
}
