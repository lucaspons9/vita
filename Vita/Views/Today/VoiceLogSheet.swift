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
    @State private var day: Date
    @State private var showPaywall = false
    @State private var askAI = false
    @FocusState private var fieldFocused: Bool
    @State private var keyboardUp = false
    @State private var micTaps = 0

    init(initialType: MealType? = nil, day: Date = .now) {
        self.initialType = initialType
        _day = State(initialValue: day)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !results.isEmpty {
                    MealsResultView(meals: $results) { text in await state.analyzeFood(text).0.first }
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
        .onAppear {
            mealType = initialType ?? Self.guessType(state.effectiveProfile)
            if !state.pro.isPro { typing = true }
        }
        // Subscribed from the paywall (or Pro finished loading): offer the mic; lapsed: back to typing.
        .onChange(of: state.pro.isPro) { _, pro in
            guard results.isEmpty, !analyzing else { return }
            if !pro { speech.stop() }
            withAnimation { typing = !pro }
            fieldFocused = !pro
        }
        .sheet(isPresented: $showPaywall) { PaywallSheet() }
        .aiConsentAlert(isPresented: $askAI, state: state) { estimate(currentText) }
        .onDisappear { speech.stop() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
    }

    // MARK: Recorder

    private var recorder: some View {
        VStack(spacing: 28) {
            Text(speech.isRecording ? "Listening…" : "What did you eat?")
                .font(.system(size: 28, weight: .bold))
                .padding(.top, 20)

            DayPicker(day: $day).padding(.horizontal, 22)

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
                            .foregroundStyle(speech.isRecording ? Color.white : Palette.onInk)
                    }
                    .animation(.easeOut(duration: 0.12), value: speech.level)
                    .animation(.smooth, value: speech.isRecording)
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.impact(weight: .medium), trigger: micTaps)
            }

            if let error = speech.errorMessage {
                Text(error).font(.system(size: 14)).foregroundStyle(Palette.protein).multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            Spacer()

            if state.pro.isPro {
                Button(typing ? "Use voice instead" : "Type instead") {
                    speech.stop()
                    withAnimation { typing.toggle() }
                    fieldFocused = typing
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.secondary)
            } else {
                // Dictation is a Vita Pro feature.
                Button { fieldFocused = false; showPaywall = true } label: {
                    Label("Log by voice with Vita Pro", systemImage: "lock.fill")
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.secondary)
            }
        }
        .foregroundStyle(Palette.ink)
    }

    @ViewBuilder
    private var bottomBar: some View {
        if !results.isEmpty {
            if keyboardUp {
                // Keeps the field being edited clear of the keyboard's Done button.
                Color.clear.frame(height: 60)
            } else {
                Button(saveTitle, action: save)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 22).padding(.bottom, 8)
            }
        } else if !analyzing {
            Button("Log it", action: analyze)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(currentText.isEmpty)
                .padding(.horizontal, 22).padding(.bottom, 8)
        }
    }

    private var saveTitle: String {
        let what = results.count > 1 ? "Save \(results.count) meals" : "Save"
        if Calendar.current.isDateInToday(day) { return what }
        let when = Calendar.current.isDateInYesterday(day) ? "yesterday" : day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        return "\(what) for \(when)"
    }

    private var currentText: String {
        (typing ? typed : speech.transcript).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func toggleRecording() {
        micTaps += 1
        guard state.pro.isPro else { speech.stop(); showPaywall = true; return }
        if speech.isRecording { speech.stop() } else { Task { await speech.start() } }
    }

    private func analyze() {
        let text = currentText
        guard !text.isEmpty else { return }
        speech.stop()
        fieldFocused = false
        if state.pro.isPro, !state.aiConsent { askAI = true } else { estimate(text) }
    }

    private func estimate(_ text: String) {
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
            let type = r.type ?? mealType
            state.addMeal(Meal(date: state.mealDate(type, on: day), type: type, title: r.title,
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

/// One card per meal described: what you ate in your words, then calories, protein and fat. Everything is editable.
private struct MealsResultView: View {
    @Binding var meals: [FoodAnalysis]
    var reanalyze: (String) async -> FoodAnalysis?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(meals.count > 1 ? "\(meals.count) meals" : "Your meal")
                    .font(.system(size: 26, weight: .bold))
                    .padding(.top, 8)
                ForEach($meals) { $meal in
                    MealCard(meal: $meal, reanalyze: reanalyze) {
                        withAnimation { meals.removeAll { $0.id == meal.id } }
                    }
                }
                Text("Tap the text or any number to fix it.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 22)
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.warning, trigger: meals.count) { old, new in new < old }
    }
}

private struct MealCard: View {
    @Binding var meal: FoodAnalysis
    var reanalyze: (String) async -> FoodAnalysis?
    var onRemove: () -> Void

    @State private var showItems = false
    @State private var editingDish = false
    @State private var dishDraft = ""
    @State private var updating = false
    @State private var removedItems = 0
    @FocusState private var focus: Field?

    private enum Field: Hashable { case dish, calories, protein, fat }

    private var dishText: String { meal.dish.isEmpty ? meal.title : meal.dish }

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
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(Palette.stroke)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove meal")
                }

                dish

                HStack(spacing: 8) {
                    stat("Calories", \.calories, "kcal", Palette.ink, .calories)
                    stat("Protein", \.protein, "g", Palette.protein, .protein)
                    stat("Fat", \.fat, "g", Palette.fat, .fat)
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
                                    removedItems += 1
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
        .sensoryFeedback(.selection, trigger: meal.type)
        .sensoryFeedback(.warning, trigger: removedItems)
        .toolbar {
            if focus != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        if focus == .dish { updateDish() } else { focus = nil }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var dish: some View {
        if editingDish {
            HStack(alignment: .top, spacing: 8) {
                TextField("What did you eat?", text: $dishDraft, axis: .vertical)
                    .font(.system(size: 20, weight: .semibold))
                    .focused($focus, equals: .dish)
                    .submitLabel(.done)
                    .onSubmit(updateDish)
                if updating {
                    ProgressView()
                } else {
                    Button("Update", action: updateDish)
                        .font(.system(size: 14, weight: .semibold))
                        .disabled(dishDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        } else {
            Button {
                dishDraft = dishText
                editingDish = true
                focus = .dish
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(dishText)
                        .font(.system(size: 20, weight: .semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "pencil").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                }
                .foregroundStyle(Palette.ink)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit what you ate")
        }
    }

    /// New text → new estimate for this card only, keeping its meal type.
    private func updateDish() {
        let text = dishDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        focus = nil
        guard !text.isEmpty, text != dishText else { editingDish = false; return }
        updating = true
        Task {
            if var fresh = await reanalyze(text) {
                fresh.id = meal.id
                fresh.type = meal.type
                fresh.dish = text
                withAnimation(.smooth) { meal = fresh }
            }
            updating = false
            editingDish = false
        }
    }

    /// Typing a new total spreads it over the items in proportion, so details stay consistent.
    private func total(_ key: WritableKeyPath<FoodItem, Int>) -> Binding<Int> {
        Binding(
            get: { meal.items.reduce(0) { $0 + $1[keyPath: key] } },
            set: { newTotal in
                let newTotal = max(newTotal, 0)
                let old = meal.items.reduce(0) { $0 + $1[keyPath: key] }
                guard !meal.items.isEmpty, newTotal != old else { return }
                var assigned = 0
                for i in meal.items.indices {
                    let v: Int
                    if i == meal.items.count - 1 {
                        v = newTotal - assigned
                    } else if old > 0 {
                        v = Int((Double(meal.items[i][keyPath: key]) * Double(newTotal) / Double(old)).rounded())
                    } else {
                        v = i == 0 ? newTotal : 0
                    }
                    meal.items[i][keyPath: key] = max(v, 0)
                    assigned += max(v, 0)
                }
            }
        )
    }

    private func stat(_ title: String, _ key: WritableKeyPath<FoodItem, Int>, _ unit: String, _ color: Color, _ field: Field) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                TextField("0", value: total(key), format: .number)
                    .keyboardType(.numberPad)
                    .focused($focus, equals: field)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .fixedSize()
                    .accessibilityLabel(title)
                Text(unit).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.card))
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }
}
