import SwiftUI

/// Logging food. With AI features (the subscription or your own OpenAI key) the main way is voice: tap the mic, say everything you ate (any meals, any day in the
/// last two weeks, Spanish or English), tap stop. The audio goes to Vita's server and OpenAI and comes back as one
/// card per meal: what you ate, calories, protein, carbs, fat, the meal and the day. No transcript is shown.
/// Typing is the fallback (and the only way without AI features, matched against the built-in food list).
struct VoiceLogSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @State private var recorder = AudioRecorder()
    @State private var typed = ""
    @State private var typing = false
    @State private var analyzing = false
    @State private var results: [FoodAnalysis] = []
    /// What was sent, kept on the meals (typed text; for voice each meal keeps its own dish text).
    @State private var sentText = ""
    var initialType: MealType?
    @State private var mealType: MealType = .snack
    @State private var day: Date
    @State private var showPaywall = false
    @State private var askAI = false
    @State private var voiceMessage: String?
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
                    MealsResultView(meals: $results, defaultDay: day) { text in await state.analyzeFood(text).0.first }
                } else if analyzing {
                    VStack(spacing: 16) {
                        ProgressView().controlSize(.large)
                        Text(typing ? "Estimating nutrition…" : "Listening back and counting…")
                            .foregroundStyle(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    recorderView
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { recorder.cancel(); dismiss() } label: { Image(systemName: "xmark") }
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .onAppear {
            mealType = initialType ?? Self.guessType(state.effectiveProfile)
            // No AI features, or AI estimates declined: typing (voice needs the AI).
            if !state.aiUnlocked || state.aiDeclined { typing = true }
            recorder.onLimit = { sendRecording() }
        }
        // AI features turned on from the paywall (or the subscription finished loading): offer the mic; lapsed: back to typing.
        .onChange(of: state.aiUnlocked) { _, pro in
            guard results.isEmpty, !analyzing else { return }
            if !pro { recorder.cancel() }
            let type = !pro || state.aiDeclined
            withAnimation { typing = type }
            fieldFocused = type
        }
        .sheet(isPresented: $showPaywall) { PaywallSheet() }
        .aiConsentAlert(isPresented: $askAI, state: state) {
            if typing {
                estimate(typedText)
            } else if state.aiConsent {
                toggleRecording()
            } else {
                // Voice needs the AI; without permission, typing with the built-in food list.
                withAnimation { typing = true }
                fieldFocused = true
            }
        }
        .onDisappear { recorder.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
    }

    // MARK: Recorder

    private var recorderView: some View {
        VStack(spacing: 28) {
            Text(recorder.isRecording ? "Listening…" : "What did you eat?")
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
                    .onSubmit(analyzeTyped)
                    .padding(.horizontal, 28)
            } else {
                Group {
                    if recorder.isRecording {
                        Text(Duration.seconds(recorder.elapsed).formatted(.time(pattern: .minuteSecond)))
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Palette.ink)
                    } else {
                        Text("“Ayer desayuné tostadas con aceite y un café, y hoy pasta con pollo para comer”")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Palette.secondary.opacity(0.7))
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .frame(minHeight: 60)

                Button(action: toggleRecording) {
                    ZStack {
                        Circle().fill(Palette.ink.opacity(0.06))
                            .frame(width: 200, height: 200)
                            .scaleEffect(recorder.isRecording ? 1 + recorder.level * 0.25 : 0.85)
                        Circle().fill(Palette.ink.opacity(0.08))
                            .frame(width: 150, height: 150)
                            .scaleEffect(recorder.isRecording ? 1 + recorder.level * 0.15 : 0.9)
                        Circle().fill(recorder.isRecording ? Palette.food : Palette.ink)
                            .frame(width: 104, height: 104)
                        Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(recorder.isRecording ? Color.white : Palette.onInk)
                    }
                    .animation(.easeOut(duration: 0.12), value: recorder.level)
                    .animation(.smooth, value: recorder.isRecording)
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.impact(weight: .medium), trigger: micTaps)
                .accessibilityLabel(recorder.isRecording ? "Stop and log" : "Record what you ate")

                Text(recorder.isRecording ? "Tap stop when you're done" : "Any meals, any day, English or Spanish")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
            }

            if let error = voiceMessage ?? recorder.errorMessage {
                Text(error).font(.system(size: 14)).foregroundStyle(Palette.protein).multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            Spacer()

            if state.aiUnlocked, state.aiDeclined {
                // Asked once and declined: no popup, just this line.
                AIOffNote {
                    voiceMessage = nil
                    withAnimation { typing = false }
                    fieldFocused = false
                }
            } else if state.aiUnlocked {
                Button(typing ? "Use voice instead" : "Type instead") {
                    recorder.cancel()
                    voiceMessage = nil
                    withAnimation { typing.toggle() }
                    fieldFocused = typing
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.secondary)
            } else {
                // Dictation is an AI feature.
                Button { fieldFocused = false; showPaywall = true } label: {
                    Label("Log by voice with AI features", systemImage: "lock.fill")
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
        } else if !analyzing && typing {
            Button("Log it", action: analyzeTyped)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(typedText.isEmpty)
                .padding(.horizontal, 22).padding(.bottom, 8)
        }
    }

    private var saveTitle: String {
        let what = results.count > 1 ? "Save \(results.count) meals" : "Save"
        let days = Set(results.map { Calendar.current.startOfDay(for: $0.day ?? day) })
        guard days.count == 1, let only = days.first, !Calendar.current.isDateInToday(only) else { return what }
        let when = Calendar.current.isDateInYesterday(only) ? "yesterday" : only.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        return "\(what) for \(when)"
    }

    private var typedText: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: Voice

    private func toggleRecording() {
        micTaps += 1
        guard state.aiUnlocked else { recorder.cancel(); showPaywall = true; return }
        if state.voiceDemo { send(Data()); return }
        if recorder.isRecording { sendRecording(); return }
        // The recording goes to OpenAI: ask first, once. Declined: typing.
        guard state.aiConsent else {
            if state.shouldAskAI { askAI = true } else { withAnimation { typing = true }; fieldFocused = true }
            return
        }
        voiceMessage = nil
        Task { _ = await recorder.start() }
    }

    private func sendRecording() {
        guard let audio = recorder.finish() else { return }
        send(audio)
    }

    private func send(_ audio: Data) {
        withAnimation { analyzing = true }
        Task {
            let result = await state.analyzeFood(audio: audio)
            withAnimation(.smooth) {
                analyzing = false
                switch result {
                case .meals(let meals):
                    sentText = ""
                    show(meals)
                case .noFood:
                    voiceMessage = "I didn't catch any food. Try again, e.g. “a coffee and a croissant for breakfast”."
                case .dailyLimit:
                    voiceMessage = "You've reached today's AI limit. Type it instead and it'll use the built-in food list."
                    typing = true
                case .unavailable:
                    voiceMessage = "Couldn't reach Vita. Check your connection, or type it instead."
                case .keyProblem(let problem):
                    voiceMessage = problem.message
                case .needsPro:
                    break
                }
            }
            if case .needsPro = result { showPaywall = true }
        }
    }

    // MARK: Typing

    private func analyzeTyped() {
        let text = typedText
        guard !text.isEmpty else { return }
        fieldFocused = false
        // Asked only the first time; after "Don't allow" it uses the built-in food list without asking.
        if state.aiUnlocked, state.shouldAskAI { askAI = true } else { estimate(text) }
    }

    private func estimate(_ text: String) {
        withAnimation { analyzing = true }
        Task {
            let (meals, offerPro) = await state.analyzeFood(text)
            withAnimation(.smooth) {
                sentText = text
                show(meals)
                analyzing = false
            }
            if offerPro { showPaywall = true }
        }
    }

    /// Meals without a named meal get the one you're probably logging (by time of day, or the reminder you tapped).
    private func show(_ meals: [FoodAnalysis]) {
        let guess = mealType
        if meals.count == 1, let named = meals[0].type { mealType = named }
        results = meals.map { var m = $0; m.type = m.type ?? guess; return m }
    }

    private func save() {
        guard !results.isEmpty else { return }
        for r in results {
            let type = r.type ?? mealType
            state.addMeal(Meal(date: state.mealDate(type, on: r.day ?? day), type: type, title: r.title,
                               transcript: r.dish.isEmpty ? sentText : r.dish, items: r.items, healthScore: r.healthScore))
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

/// One card per meal described: meal and day, what you ate in your words, then calories, protein, carbs and fat.
/// Everything is editable.
private struct MealsResultView: View {
    @Binding var meals: [FoodAnalysis]
    /// Day of meals the user didn't put a day on.
    var defaultDay: Date
    var reanalyze: (String) async -> FoodAnalysis?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(meals.count > 1 ? "\(meals.count) meals" : "Your meal")
                    .font(.system(size: 26, weight: .bold))
                    .padding(.top, 8)
                ForEach($meals) { $meal in
                    MealCard(meal: $meal, defaultDay: defaultDay, reanalyze: reanalyze) {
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
    var defaultDay: Date
    var reanalyze: (String) async -> FoodAnalysis?
    var onRemove: () -> Void

    @State private var showItems = false
    @State private var editingDish = false
    @State private var dishDraft = ""
    @State private var updating = false
    @State private var removedItems = 0
    @FocusState private var focus: Field?

    private enum Field: Hashable { case dish, calories, protein, carbs, fat }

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
                    dayMenu
                    Spacer()
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(Palette.stroke)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove meal")
                }

                dish

                VStack(spacing: 8) {
                    stat("Calories", \.calories, "kcal", Palette.ink, .calories)
                    HStack(spacing: 8) {
                        stat("Protein", \.protein, "g", Palette.protein, .protein)
                        stat("Carbs", \.carbs, "g", Palette.carbs, .carbs)
                        stat("Fat", \.fat, "g", Palette.fat, .fat)
                    }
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
        .sensoryFeedback(.selection, trigger: meal.day)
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

    private var day: Date { Calendar.current.startOfDay(for: meal.day ?? defaultDay) }

    /// Today, yesterday or the day you said; any of the last 14 days.
    private var dayMenu: some View {
        Menu {
            ForEach(0..<14, id: \.self) { back in
                let d = Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: .now))!
                Button(Self.label(d)) { meal.day = d }
            }
        } label: {
            Label(Self.label(day), systemImage: "calendar")
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(Palette.ink)
                .background(Capsule().fill(Palette.card))
        }
    }

    static func label(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated).day())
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
                fresh.day = meal.day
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
