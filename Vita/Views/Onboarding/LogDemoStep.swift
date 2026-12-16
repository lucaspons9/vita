import SwiftUI

/// Onboarding, "Try it": the user says what they ate today and yesterday and sees it come back as meals, with
/// calories, on the right days. Continue saves them to the log. Free (the server caps it per iPhone) and skippable.
struct LogDemoStep: View {
    @Environment(AppState.self) private var state
    var progress: Double
    var back: () -> Void
    var next: () -> Void

    private enum Phase: Equatable { case idle, recording, loading, results }

    /// One per app launch: the server counts free recordings per onboarding run, so going back and forth is one run.
    private static let run = UUID()

    @State private var phase: Phase = .idle
    @State private var recorder = AudioRecorder()
    @State private var meals: [FoodAnalysis] = []
    @State private var counted = false
    @State private var message: String?
    /// The server said no more free tries (this onboarding or this iPhone).
    @State private var noMoreTries = false
    @State private var askAI = false
    @State private var request: Task<Void, Never>?

    var body: some View {
        Group {
            switch phase {
            case .loading: AnalyzingView(typed: false, finished: counted).background(Palette.background)
            case .results: results
            case .idle, .recording: ask
            }
        }
        .aiConsentAlert(isPresented: $askAI, state: state) {
            if state.aiConsent { start() }
        }
        .onDisappear {
            recorder.cancel()
            request?.cancel()
        }
    }

    // MARK: Ask

    private var ask: some View {
        let recording = phase == .recording
        let secondary: (String, () -> Void)? = recording ? ("Cancel", { cancel() }) : (noMoreTries ? nil : ("Skip", next))
        return OnboardingScaffold(
            title: recording ? "Listening…" : "Try it",
            subtitle: "Tell Vita what you ate today and yesterday. Say it however it comes out.",
            progress: progress,
            buttonTitle: recording ? "Done" : (noMoreTries ? "Continue" : "Start talking"),
            back: { recorder.cancel(); back() },
            next: {
                if recording { finish() } else if noMoreTries { next() } else { start() }
            },
            secondary: secondary
        ) {
            VStack(spacing: 22) {
                MicPulse(active: recording, level: recorder.level) {
                    if recording { finish() } else if !noMoreTries { start() }
                }
                .accessibilityLabel(recording ? "Finish recording" : "Say what you ate")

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
                    Text("“Today a coffee and a croissant, and yesterday, umm, pizza for dinner and two beers”")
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
        guard state.aiConsent else { askAI = true; return }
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
        counted = false
        withAnimation(.smooth) { phase = .loading }
        request = Task {
            let result: VitaAPI.TryResult
            if state.voiceDemo {
                if case .meals(let sample) = await state.analyzeFood(audio: audio) { result = .ok(sample) } else { result = .unavailable }
            } else {
                result = await VitaAPI.tryLogging(audio: audio, session: Self.run)
            }
            guard !Task.isCancelled else { return }
            if case .ok = result {
                // Let the rings close before the meals appear.
                counted = true
                try? await Task.sleep(for: .milliseconds(950))
            }
            withAnimation(.smooth) {
                switch result {
                case .ok(let found):
                    meals = found
                    phase = .results
                    return
                case .noFood:
                    message = "I didn't catch any food. Try again, e.g. “a coffee this morning and pasta yesterday”."
                case .limit:
                    message = "That's all the free tries for now."
                    noMoreTries = true
                case .unavailable:
                    message = "Couldn't reach Vita. Check your connection and try again, or skip."
                }
                phase = .idle
            }
        }
    }

    // MARK: Results

    private var results: some View {
        OnboardingScaffold(
            title: "That's it",
            subtitle: meals.count == 1 ? "1 meal, counted and ready in your log." : "\(meals.count) meals, counted and on the right days.",
            progress: progress,
            buttonTitle: "Add to my log",
            back: { withAnimation(.smooth) { phase = .idle } },
            next: save,
            secondary: ("Try again", { withAnimation(.smooth) { phase = .idle } })
        ) {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(meals) { meal in
                        TriedMealRow(meal: meal)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func save() {
        for meal in meals {
            let type = meal.type ?? .snack
            state.addMeal(Meal(date: state.mealDate(type, on: meal.day ?? .now), type: type, title: meal.title,
                               transcript: meal.dish, items: meal.items, healthScore: meal.healthScore,
                               standard: meal.standard.isEmpty ? nil : meal.standard))
        }
        // Coming back to this page shouldn't offer to add them twice.
        meals = []
        phase = .idle
        next()
    }
}

private struct TriedMealRow: View {
    var meal: FoodAnalysis

    var body: some View {
        let type = meal.type ?? .snack
        HStack(spacing: 12) {
            Image(systemName: type.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.food)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Palette.food.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(type.title) · \(day)")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                Text(meal.dish.isEmpty ? meal.title : meal.dish)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Text("\(meal.items.reduce(0) { $0 + $1.calories }) kcal")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
                .fixedSize()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.stroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var day: String {
        let date = meal.day ?? .now
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).day())
    }
}
