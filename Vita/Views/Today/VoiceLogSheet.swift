import SwiftUI

struct VoiceLogSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @State private var speech = SpeechRecognizer()
    @State private var typed = ""
    @State private var typing = false
    @State private var analyzing = false
    @State private var results: [FoodAnalysis] = []
    var initialType: MealType?
    @State private var mealType: MealType = .snack
    @State private var showPaywall = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if !results.isEmpty {
                    MealsResultView(meals: $results)
                } else if analyzing {
                    VStack(spacing: 16) {
                        ProgressView().controlSize(.large)
                        Text("Estimating nutrition…").foregroundStyle(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    recorder
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { speech.stop(); dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .onAppear { mealType = initialType ?? Self.guessType(state.effectiveProfile) }
        .sheet(isPresented: $showPaywall) { PaywallSheet() }
        .onDisappear { speech.stop() }
    }

    // MARK: Recorder

    private var recorder: some View {
        VStack(spacing: 28) {
            Text(speech.isRecording ? "Listening…" : "What did you eat?")
                .font(.system(size: 28, weight: .bold))
                .padding(.top, 20)

            Spacer()

            if typing {
                TextField("e.g. Two eggs, toast and a coffee", text: $typed, axis: .vertical)
                    .font(.system(size: 22, weight: .medium))
                    .multilineTextAlignment(.center)
                    .focused($fieldFocused)
                    .submitLabel(.done)
                    .onSubmit(analyze)
                    .padding(.horizontal, 28)
            } else {
                Text(speech.transcript.isEmpty ? "“Chicken salad and an apple”" : speech.transcript)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(speech.transcript.isEmpty ? Palette.secondary.opacity(0.6) : Palette.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .animation(.smooth, value: speech.transcript)

                Button(action: toggleRecording) {
                    ZStack {
                        Circle().fill(Palette.ink.opacity(0.06))
                            .frame(width: 200, height: 200)
                            .scaleEffect(speech.isRecording ? 1 + speech.level * 0.25 : 0.85)
                        Circle().fill(Palette.ink.opacity(0.08))
                            .frame(width: 150, height: 150)
                            .scaleEffect(speech.isRecording ? 1 + speech.level * 0.15 : 0.9)
                        Circle().fill(speech.isRecording ? Palette.food : Palette.ink)
                            .frame(width: 104, height: 104)
                        Image(systemName: speech.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .animation(.easeOut(duration: 0.12), value: speech.level)
                    .animation(.smooth, value: speech.isRecording)
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.impact(weight: .medium), trigger: speech.isRecording)
            }

            if let error = speech.errorMessage {
                Text(error).font(.system(size: 14)).foregroundStyle(Palette.protein).multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            Spacer()

            if let left = state.freeAILogsLeft, left <= 10, !state.pro.isPro, !state.usesOwnKey {
                Button(left == 0 ? "Free AI logs used up · Get Vita Pro" : "\(left) free AI logs left") { showPaywall = true }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondary)
            }

            Button(typing ? "Use voice instead" : "Type instead") {
                speech.stop()
                withAnimation { typing.toggle() }
                fieldFocused = typing
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Palette.secondary)
        }
        .foregroundStyle(Palette.ink)
    }

    @ViewBuilder
    private var bottomBar: some View {
        if !results.isEmpty {
            HStack(spacing: 12) {
                Button {
                    results = []
                    typed = ""
                    speech.transcript = ""
                } label: {
                    Label("Redo", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity).frame(height: 58)
                        .overlay(Capsule().stroke(Palette.stroke, lineWidth: 1.5))
                }
                Button(results.count > 1 ? "Save \(results.count) meals" : "Done", action: save)
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 22).padding(.bottom, 8)
        } else if !analyzing {
            Button("Log it", action: analyze)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(currentText.isEmpty)
                .padding(.horizontal, 22).padding(.bottom, 8)
        }
    }

    private var currentText: String {
        (typing ? typed : speech.transcript).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func toggleRecording() {
        if speech.isRecording { speech.stop() } else { Task { await speech.start() } }
    }

    private func analyze() {
        let text = currentText
        guard !text.isEmpty else { return }
        speech.stop()
        fieldFocused = false
        withAnimation { analyzing = true }
        Task {
            let (meals, offerPro) = await state.analyzeFood(text)
            let guess = mealType
            withAnimation(.smooth) {
                if meals.count == 1, let named = meals[0].type { mealType = named }
                results = meals.map { var m = $0; m.type = m.type ?? guess; return m }
                analyzing = false
            }
            if offerPro { showPaywall = true }
        }
    }

    private func save() {
        guard !results.isEmpty else { return }
        for r in results {
            state.addMeal(Meal(date: .now, type: r.type ?? mealType, title: r.title,
                               transcript: r.dish.isEmpty ? currentText : r.dish, items: r.items, healthScore: r.healthScore))
        }
        dismiss()
    }

    static func guessType(_ p: UserProfile) -> MealType {
        let m = Date.now.minutesSinceMidnight
        let options: [(MealType, Int)] = [(.breakfast, p.breakfastMinutes), (.lunch, p.lunchMinutes), (.dinner, p.dinnerMinutes)]
        let closest = options.min { abs($0.1 - m) < abs($1.1 - m) }!
        return abs(closest.1 - m) <= 90 ? closest.0 : .snack
    }
}

/// One card per meal described: what you ate in your words, then calories, protein and fat.
private struct MealsResultView: View {
    @Binding var meals: [FoodAnalysis]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(meals.count > 1 ? "\(meals.count) meals" : "Your meal")
                    .font(.system(size: 26, weight: .bold))
                    .padding(.top, 8)
                ForEach($meals) { $meal in
                    MealCard(meal: $meal, canRemove: meals.count > 1) {
                        withAnimation { meals.removeAll { $0.id == meal.id } }
                    }
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 22)
        }
    }
}

private struct MealCard: View {
    @Binding var meal: FoodAnalysis
    var canRemove: Bool
    var onRemove: () -> Void
    @State private var showItems = false

    var body: some View {
        let items = meal.items
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Menu {
                        ForEach(MealType.allCases) { t in
                            Button { meal.type = t } label: { Label(t.title, systemImage: t.symbol) }
                        }
                    } label: {
                        Label(meal.type?.title ?? "Meal", systemImage: meal.type?.symbol ?? "fork.knife")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundStyle(Palette.ink)
                            .background(Capsule().fill(Palette.card))
                    }
                    Spacer()
                    if canRemove {
                        Button(action: onRemove) {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(Palette.stroke)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove meal")
                    }
                }

                Text(meal.dish.isEmpty ? meal.title : meal.dish)
                    .font(.system(size: 20, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    stat("Calories", items.reduce(0) { $0 + $1.calories }, "kcal", Palette.ink)
                    stat("Protein", items.reduce(0) { $0 + $1.protein }, "g", Palette.protein)
                    stat("Fat", items.reduce(0) { $0 + $1.fat }, "g", Palette.fat)
                }

                Button {
                    withAnimation(.smooth) { showItems.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(showItems ? "Hide details" : "Details · \(items.count) item\(items.count == 1 ? "" : "s")")
                        Image(systemName: showItems ? "chevron.up" : "chevron.down")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                }
                .buttonStyle(.plain)

                if showItems {
                    ForEach(items) { item in
                        HStack {
                            Text(item.name).font(.system(size: 15))
                            Spacer()
                            Text("\(item.calories) kcal").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                            if items.count > 1 {
                                Button {
                                    withAnimation { meal.items.removeAll { $0.id == item.id } }
                                } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle(Palette.stroke)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(item.name)")
                            }
                        }
                    }
                }
            }
        }
    }

    private func stat(_ title: String, _ value: Int, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(value)").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(color)
                Text(unit).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
    }
}
