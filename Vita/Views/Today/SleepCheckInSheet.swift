import SwiftUI

struct SleepCheckInSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var hours: Double = 7.5
    @State private var quality: SleepQuality?
    /// The morning you woke up.
    @State private var day: Date
    /// Counts taps (not prefills on load) so opening the sheet or changing day stays silent.
    @State private var picks = 0

    init(day: Date = .now) { _day = State(initialValue: day) }

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 18) {
                Text("How long did you sleep?")
                    .font(.system(size: 24, weight: .bold))
                DayPicker(day: $day)
                Text(nightLabel)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
            }
            .padding(.top, 40)

            HStack(spacing: 28) {
                stepButton("minus") { setHours(hours - 0.25) }
                Text(Coach.formatHours(hours))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .frame(minWidth: 150)
                stepButton("plus") { setHours(hours + 0.25) }
            }

            HStack(spacing: 10) {
                ForEach(SleepQuality.allCases, id: \.self) { q in
                    Button { quality = quality == q ? nil : q; picks += 1 } label: {
                        Text(q.title)
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .foregroundStyle(quality == q ? .white : Palette.ink)
                            .background(Capsule().fill(quality == q ? Palette.sleep : Palette.card))
                    }
                    .buttonStyle(PressableStyle())
                }
            }

            Spacer(minLength: 0)

            Button("Save") {
                state.logSleep(hours: hours, quality: quality, for: day)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .sensoryFeedback(.selection, trigger: picks)
        .onAppear(perform: load)
        .onChange(of: day) { _, _ in load() }
        .logSheetStyle()
    }

    private func setHours(_ value: Double) {
        let value = min(max(value, 2), 14)
        guard value != hours else { return }
        hours = value
        picks += 1
    }

    private func load() {
        hours = state.suggestedSleepHours(for: day)
        quality = state.sleepLog(for: day)?.quality
    }

    private var nightLabel: String {
        if Calendar.current.isDateInToday(day) { return "Last night" }
        let before = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day
        let f = Date.FormatStyle.dateTime.weekday(.abbreviated).day()
        return "Night of \(before.formatted(f)) → \(day.formatted(f))"
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 52, height: 52)
                .background(Circle().fill(Palette.card))
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(Palette.ink)
    }
}
