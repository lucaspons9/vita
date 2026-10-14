import SwiftUI

/// Two taps: what you did, how long.
struct WorkoutLogSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var kind: WorkoutKind?
    @State private var minutes = 30
    @State private var day: Date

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
                    Button { kind = k } label: {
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
                    Button { minutes = d } label: {
                        Text("\(d) min")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .foregroundStyle(minutes == d ? .white : Palette.ink)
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
        .sensoryFeedback(.selection, trigger: kind)
        .onAppear { kind = state.workoutLogs.last?.kind }
    }
}

/// Today: this week's active minutes against the goal, recent workouts, and a quick add.
struct WorkoutsCard: View {
    @Environment(AppState.self) private var state
    var onAdd: () -> Void

    var body: some View {
        let goal = state.plan.weeklyActiveMinutes
        let done = state.weekActiveMinutes
        let recent = Array(state.weekWorkouts.suffix(5).reversed())
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "figure.run").foregroundStyle(Palette.steps)
                    Text("Workouts").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button(action: onAdd) {
                        Label("Add", systemImage: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Capsule().fill(Palette.card))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Log a workout")
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(done)").font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("of \(goal) min this week").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                }
                ProgressView(value: Double(min(done, goal)), total: Double(max(goal, 1)))
                    .tint(Palette.steps)
                if recent.isEmpty {
                    Text(state.daysWithoutWorkout >= Coach.workoutGapDays
                         ? "No workout in \(state.daysWithoutWorkout) days. A short walk counts."
                         : "Nothing logged this week yet.")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recent) { w in
                                Label("\(w.minutes) min", systemImage: w.kind.symbol)
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(Palette.card))
                                    .contextMenu {
                                        if !w.fromHealth {
                                            Button("Delete", systemImage: "trash", role: .destructive) { state.deleteWorkout(w) }
                                        }
                                    }
                            }
                        }
                    }
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }
}
