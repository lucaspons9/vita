import SwiftUI

/// Onboarding, "What do you usually eat?": say a few dishes, Vita turns them into cards (at most 20; "chicken with
/// rice or salad" becomes two) that go to My dishes, so Next up can suggest them and similar ones. Free, by voice
/// only, and skippable. The server allows a few onboardings per iPhone and a few recordings in each. Also opens from
/// My dishes as a sheet (no `progress`, its own `session`), counted the same way.
struct DishesStep: View {
    @Environment(AppState.self) private var state
    var progress: Double?
    var session: UUID? = nil
    var skipTitle = "Skip"
    var back: () -> Void
    var next: () -> Void

    private enum Phase: Equatable { case idle, recording, loading, results }

    @State private var phase: Phase = .idle
    @State private var recorder = AudioRecorder()
    @State private var found: [Dish] = []
    @State private var removed: Set<UUID> = []
    @State private var message: String?
    /// The server said no more recordings (this onboarding or this iPhone).
    @State private var noMoreRecordings = false

    private var kept: [Dish] { found.filter { !removed.contains($0.id) } }

    var body: some View {
        switch phase {
        case .loading: FindingDishesView()
        case .results: results
        case .idle, .recording: ask
        }
    }

    // MARK: Ask

    private var ask: some View {
        let recording = phase == .recording
        let secondary: (String, () -> Void)? = recording ? ("Cancel", { cancel() }) : (noMoreRecordings ? nil : (skipTitle, { next() }))
        return OnboardingScaffold(
            title: "What do you usually eat?",
            subtitle: "Say a few dishes you eat often. Mention lunch or dinner if you like, or don't: we'll fill it in.",
            progress: progress,
            buttonTitle: recording ? "Done" : (noMoreRecordings ? "Continue" : "Start talking"),
            back: { recorder.cancel(); back() },
            next: {
                if recording { finish() } else if noMoreRecordings { next() } else { start() }
            },
            secondary: secondary
        ) {
            VStack(spacing: 22) {
                MicPulse(active: recording, level: recorder.level) {
                    if recording { finish() } else if !noMoreRecordings { start() }
                }
                .accessibilityIdentifier("record-dishes")

                if recording {
                    Text(Duration.seconds(recorder.elapsed).formatted(.time(pattern: .minuteSecond)))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondary)
                } else if let message = message ?? recorder.errorMessage {
                    Text(message)
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.protein)
                        .multilineTextAlignment(.center)
                } else {
                    Text("“Oatmeal for breakfast, chicken with rice or salad, lentils, and salmon for dinner”")
                        .font(.system(size: 16))
                        .italic()
                        .foregroundStyle(Palette.secondary)
                        .multilineTextAlignment(.center)
                }

                Label("Your recording is sent to OpenAI to understand it, and isn't stored.", systemImage: "lock.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
        }
        .onAppear { recorder.onLimit = { finish() } }
    }

    private func start() {
        message = nil
        if state.voiceDemo { send(Data()); return }
        Task { if await recorder.start() { withAnimation(.smooth) { phase = .recording } } }
    }

    private func cancel() {
        recorder.cancel()
        withAnimation(.smooth) { phase = .idle }
    }

    private func finish() {
        guard phase == .recording else { return }
        guard let audio = recorder.finish() else { withAnimation(.smooth) { phase = .idle }; return }
        send(audio)
    }

    private func send(_ audio: Data) {
        withAnimation(.smooth) { phase = .loading }
        Task {
            let result = await state.onboardingDishes(audio: audio, session: session)
            withAnimation(.smooth) {
                switch result {
                case .ok(let dishes):
                    found = dishes
                    removed = []
                    phase = .results
                case .noFood:
                    message = "I didn't catch any dishes. Try again, e.g. “pasta, chicken with rice, salads”."
                    phase = .idle
                case .recordingLimit:
                    message = "That's all the recordings for now. You can add dishes later in My dishes."
                    noMoreRecordings = true
                    phase = found.isEmpty ? .idle : .results
                case .onboardingLimit:
                    message = "Free dish setup has been used on this iPhone. You can add dishes later in My dishes."
                    noMoreRecordings = true
                    phase = .idle
                case .unavailable:
                    message = "Couldn't reach Vita. Check your connection and try again, or skip."
                    phase = .idle
                }
            }
        }
    }

    // MARK: Results

    private var results: some View {
        let again: (String, () -> Void)? = noMoreRecordings ? nil : ("Record again", { withAnimation(.smooth) { phase = .idle } })
        return OnboardingScaffold(
            title: found.count == 1 ? "We found 1 dish" : "We found \(found.count) dishes",
            subtitle: "Tap any you don't want. They go to My dishes, where you can edit them.",
            progress: progress,
            buttonTitle: kept.isEmpty ? "Continue" : "Add \(kept.count) to My dishes",
            back: { withAnimation(.smooth) { phase = .idle } },
            next: {
                state.addDishes(kept)
                next()
            },
            secondary: again
        ) {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(found) { dish in
                        DishResultCard(dish: dish, kept: !removed.contains(dish.id)) {
                            if removed.contains(dish.id) { removed.remove(dish.id) } else { removed.insert(dish.id) }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .sensoryFeedback(.selection, trigger: removed)
        }
    }
}

/// The big mic: still when waiting, pulsing with your voice while recording.
private struct MicPulse: View {
    var active: Bool
    var level: Double
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Palette.food.opacity(active ? 0.18 : 0.10))
                    .frame(width: 168, height: 168)
                    .scaleEffect(active ? 1 + level * 0.35 : 1)
                Circle()
                    .fill(Palette.food.opacity(active ? 0.28 : 0.16))
                    .frame(width: 128, height: 128)
                    .scaleEffect(active ? 1 + level * 0.2 : 1)
                Circle()
                    .fill(Palette.food)
                    .frame(width: 92, height: 92)
                    .shadow(color: Palette.food.opacity(0.45), radius: 18, y: 8)
                Image(systemName: active ? "stop.fill" : "mic.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .animation(.easeOut(duration: 0.12), value: level)
            .frame(width: 190, height: 190)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(active ? "Finish recording" : "Say the dishes you usually eat")
    }
}

/// While OpenAI answers: a calm animation and what's happening, step by step.
private struct FindingDishesView: View {
    @State private var spin = false
    @State private var stage = 0
    private let stages = ["Listening to your recording", "Splitting it into dishes", "Estimating calories and macros"]

    var body: some View {
        VStack(spacing: 30) {
            Spacer()
            ZStack {
                Circle().stroke(Palette.track, lineWidth: 8)
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(Palette.food, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 1.1).repeatForever(autoreverses: false), value: spin)
                Image(systemName: "fork.knife")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Palette.food)
                    .symbolEffect(.pulse, options: .repeating)
            }
            .frame(width: 110, height: 110)

            Text("Finding your dishes").font(.system(size: 26, weight: .bold))

            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(stages.enumerated()), id: \.offset) { i, text in
                    HStack(spacing: 10) {
                        Group {
                            if i < stage {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.ink)
                            } else if i == stage {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "circle").foregroundStyle(Palette.stroke)
                            }
                        }
                        .frame(width: 22)
                        Text(text).foregroundStyle(i <= stage ? Palette.ink : Palette.secondary)
                    }
                    .font(.system(size: 17, weight: .medium))
                }
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(Palette.background)
        .foregroundStyle(Palette.ink)
        .onAppear { spin = true }
        .task {
            // Roughly how long each part takes; the last one waits for the answer.
            for next in 1..<stages.count {
                try? await Task.sleep(for: .seconds(next == 1 ? 1.6 : 2.2))
                withAnimation(.smooth) { stage = next }
            }
        }
    }
}

/// One found dish: name, when you eat it, calories and macros. Tap to leave it out.
private struct DishResultCard: View {
    var dish: Dish
    var kept: Bool
    var toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(dish.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        ForEach([dish.meal] + (dish.alsoMeal.map { [$0] } ?? []), id: \.self) { meal in
                            Label(meal.title, systemImage: meal.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 8).frame(height: 24)
                                .foregroundStyle(Palette.food)
                                .background(Capsule().fill(Palette.food.opacity(0.14)))
                        }
                    }
                    Text("\(dish.calories) kcal · P \(dish.protein) g · C \(dish.carbs) g · F \(dish.fat) g")
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: kept ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(kept ? Palette.food : Palette.stroke)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.stroke, lineWidth: 1))
            .opacity(kept ? 1 : 0.45)
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(kept ? "Will be added" : "Left out")
    }
}
