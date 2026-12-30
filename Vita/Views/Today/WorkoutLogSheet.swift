import SwiftUI

/// Two taps: what you did, how long. With `found`, it opens filled in with a walk the app spotted.
struct WorkoutLogSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var kind: WorkoutKind?
    @State private var minutes = 30
    @State private var day: Date
    /// Counts taps (not the prefilled pick) so opening the sheet stays silent.
    @State private var picks = 0

    private let found: DetectedWalk?

    init(day: Date = .now) {
        found = nil
        _day = State(initialValue: day)
    }

    init(found: DetectedWalk) {
        self.found = found
        _day = State(initialValue: Calendar.current.startOfDay(for: found.interval.start))
        _kind = State(initialValue: found.looksLike)
        _minutes = State(initialValue: found.minutes)
    }

    /// The usual lengths, plus the found walk's own.
    private var durations: [Int] {
        Set([15, 30, 45, 60, 90] + (found.map { [$0.minutes] } ?? [])).sorted()
    }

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
                        .contentShape(RoundedRectangle(cornerRadius: 20))
                        .vitaGlass(in: RoundedRectangle(cornerRadius: 20), tint: kind == k ? Palette.steps : nil, interactive: true)
                        .overlay(alignment: .topTrailing) {
                            if kind == k {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white)
                                    .padding(7)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                    }
                    .buttonStyle(PressDownStyle())
                    .accessibilityAddTraits(kind == k ? .isSelected : [])
                }
            }

            Text("How long?").font(.system(size: 17, weight: .semibold))
            HStack(spacing: 8) {
                ForEach(durations, id: \.self) { d in
                    Button { if minutes != d { minutes = d; picks += 1 } } label: {
                        Text("\(d) min")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .foregroundStyle(minutes == d ? Palette.onInk : Palette.ink)
                            .contentShape(Capsule())
                            .vitaGlass(in: Capsule(), tint: minutes == d ? Palette.ink : nil, interactive: true)
                    }
                    .buttonStyle(PressDownStyle())
                    .accessibilityAddTraits(minutes == d ? .isSelected : [])
                }
            }

            Spacer(minLength: 0)

            Button {
                guard let kind else { return }
                if let found {
                    state.saveWalk(found, as: kind, minutes: minutes, on: day)
                } else {
                    state.addWorkout(kind, minutes: minutes, on: day)
                }
                dismiss()
            } label: {
                Text("Save")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .foregroundStyle(Palette.onInk)
                    .contentShape(Capsule())
                    .vitaGlass(in: Capsule(), tint: Palette.ink, interactive: true)
            }
            .buttonStyle(PressDownStyle())
            .disabled(kind == nil)
            .opacity(kind == nil ? 0.4 : 1)
            .accessibilityIdentifier("save-workout")
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .animation(.snappy(duration: 0.25), value: picks)
        .sensoryFeedback(.impact(weight: .medium), trigger: picks)
        .onAppear { if found == nil { kind = state.workoutLogs.last?.kind } }
    }
}

/// A deeper press than usual, so a tap on a tile is unmistakable.
private struct PressDownStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.bouncy(duration: 0.3), value: configuration.isPressed)
    }
}
