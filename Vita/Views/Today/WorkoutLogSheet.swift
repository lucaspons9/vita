import SwiftUI

/// Two taps: what you did, how long.
struct WorkoutLogSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var kind: WorkoutKind?
    @State private var minutes = 30
    @State private var day: Date
    /// Counts taps (not the prefilled pick) so opening the sheet stays silent.
    @State private var picks = 0

    init(day: Date = .now) { _day = State(initialValue: day) }

    private let durations = [15, 30, 45, 60, 90]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("What did you do?")
                .font(.system(size: 24, weight: .bold))
                .padding(.top, 40)

            DayPicker(day: $day)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(WorkoutKind.allCases) { k in
                    Button { if kind != k { kind = k; picks += 1 } } label: {
                        VStack(spacing: 6) {
                            Image(systemName: k.symbol).font(.system(size: 22))
                            Text(k.title)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 72)
                        .foregroundStyle(kind == k ? .white : Palette.ink)
                        .background(RoundedRectangle(cornerRadius: 16).fill(kind == k ? Palette.steps : Palette.card))
                    }
                    .buttonStyle(PressableStyle())
                }
            }

            Text("How long?").font(.system(size: 17, weight: .semibold))
            HStack(spacing: 8) {
                ForEach(durations, id: \.self) { d in
                    Button { if minutes != d { minutes = d; picks += 1 } } label: {
                        Text("\(d) min")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .foregroundStyle(minutes == d ? Palette.onInk : Palette.ink)
                            .background(Capsule().fill(minutes == d ? Palette.ink : Palette.card))
                    }
                    .buttonStyle(PressableStyle())
                }
            }

            Spacer(minLength: 0)

            Button("Save") {
                guard let kind else { return }
                state.addWorkout(kind, minutes: minutes, on: day)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(kind == nil)
            .opacity(kind == nil ? 0.4 : 1)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .sensoryFeedback(.selection, trigger: picks)
        .onAppear { kind = state.workoutLogs.last?.kind }
    }
}
