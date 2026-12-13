import SwiftUI

struct ProfileView: View {
    @Environment(AppState.self) private var state
    @State private var confirmReset = false
    @State private var showPaywall = false
    @State private var editing: ActivityPreset?

    var body: some View {
        @Bindable var state = state
        let plan = state.plan
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $state.focusSleep) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Busy period")
                            Text("Focus on sleep, soften other goals").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .tint(Palette.sleep)
                    Picker("Main focus", selection: $state.profile.priority) {
                        ForEach(Priority.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section("Daily goals") {
                    LabeledContent("Calories", value: "\(plan.calories.formatted()) kcal")
                    LabeledContent("Protein · Carbs · Fat", value: "\(plan.protein) · \(plan.carbs) · \(plan.fat) g")
                    LabeledContent("Steps", value: plan.steps.formatted())
                    LabeledContent("Sleep", value: Coach.formatHours(plan.sleepHours))
                    if state.focusSleep {
                        LabeledContent("Workouts", value: "\(plan.weeklyActiveMinutes) min / week")
                    } else {
                    Picker("Workouts", selection: Binding(
                        get: { state.profile.weeklyActiveGoal ?? Plan.recommendedActiveMinutes(for: state.profile) },
                        set: { state.profile.weeklyActiveGoal = $0 }
                    )) {
                        ForEach(Plan.activeMinuteOptions, id: \.self) { Text("\($0) min / week").tag($0) }
                    }
                    }
                }

                Section("About you") {
                    Picker("Goal", selection: $state.profile.goal) {
                        ForEach(Goal.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $state.profile.weightKg, in: 35...200, step: 0.5) {
                        LabeledContent("Weight", value: state.profile.usesMetric
                                       ? String(format: "%.1f kg", state.profile.weightKg)
                                       : "\(Int((state.profile.weightKg * 2.20462).rounded())) lbs")
                    }
                    Picker("Workouts / week", selection: $state.profile.activity) {
                        ForEach(Activity.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section {
                    time("Wake up", \.wakeMinutes)
                    time("Breakfast", \.breakfastMinutes)
                    time("Lunch", \.lunchMinutes)
                    time("Dinner", \.dinnerMinutes)
                    time("Bedtime", \.bedMinutes)
                } header: {
                    Text("Schedule")
                } footer: {
                    if let note = state.learnedScheduleNote { Text(note) }
                }

                Section {
                    NavigationLink { UsualDayEditor() } label: {
                        LabeledContent("Usual day of food",
                                       value: state.usualDay?.isSet == true ? "\(state.usualDay!.calories.formatted()) kcal" : "Not set")
                    }
                } footer: {
                    Text("Days count as your usual day unless you log meals. Nudge a day −10% or +10% from the Food widget.")
                }

                Section {
                    ForEach(state.activityPresets) { preset in
                        Button { editing = preset } label: {
                            Label(preset.title, systemImage: preset.kind.symbol)
                                .foregroundStyle(Palette.ink)
                        }
                    }
                    .onDelete { state.activityPresets.remove(atOffsets: $0) }
                    if state.activityPresets.count < 2 {
                        Button("Add an activity", systemImage: "plus") {
                            editing = ActivityPreset(kind: state.activityPresets.isEmpty ? .run : .gym, minutes: 30)
                        }
                    }
                } header: {
                    Text("Your usual activities")
                } footer: {
                    Text("Log them in one tap from the Activity widget on your Home Screen.")
                }

                Section {
                    Toggle("Daily check-in", isOn: Binding(
                        get: { state.notificationsOn },
                        set: { on in
                            if on { Task { await state.enableNotifications() } } else { state.notificationsOn = false }
                        }))
                    if state.notificationsOn {
                        DatePicker("Time", selection: Binding(
                            get: { .todayAt(minutes: state.checkInMinutes) },
                            set: { state.checkInMinutes = $0.minutesSinceMidnight }),
                                   displayedComponents: .hourAndMinute)
                    }
                    if state.healthConnected {
                        LabeledContent("Apple Health", value: "Connected")
                    } else {
                        Button("Connect Apple Health") { Task { await state.connectHealth() } }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("At most one a day: a short summary of your day, so you can fix anything that's off. Sleep you don't log counts as your usual night.")
                }

                Section {
                    if state.pro.isPro {
                        LabeledContent("Vita Pro", value: "Active")
                    } else if !state.usesOwnKey {
                        if let left = state.freeAILogsLeft {
                            LabeledContent("Free AI logs left", value: "\(left)")
                        }
                        Button("Get Vita Pro") { showPaywall = true }
                    }
                    if !state.pro.isPro {
                        Button("Restore purchases") { Task { await state.refreshAIStatus(); await state.pro.restore() } }
                    }
                    SecureField("Your own OpenAI key (optional)", text: $state.openAIKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Food AI")
                } footer: {
                    Text(state.usesOwnKey ? "Meals are estimated with your key, stored in the iPhone Keychain."
                                          : "AI estimates meals from what you say. Without it, Vita uses a built-in food list.")
                }

                Section {
                    Button("Start over", role: .destructive) { confirmReset = true }
                }
            }
            .navigationTitle("You")
            .sheet(isPresented: $showPaywall) { PaywallSheet() }
            .sheet(item: $editing) { preset in
                PresetEditor(preset: preset) { saved in
                    if let i = state.activityPresets.firstIndex(where: { $0.id == saved.id }) {
                        state.activityPresets[i] = saved
                    } else {
                        state.activityPresets.append(saved)
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .task { await state.refreshAIStatus() }
            .onChange(of: state.profile) { _, _ in state.refreshNudges() }
            .sensoryFeedback(.warning, trigger: confirmReset) { _, showing in showing }
            .confirmationDialog("Erase your data and redo onboarding?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Start over", role: .destructive) { state.resetAll() }
            }
        }
    }

    private func time(_ title: String, _ keyPath: WritableKeyPath<UserProfile, Int>) -> some View {
        DatePicker(title, selection: Binding(
            get: { .todayAt(minutes: state.profile[keyPath: keyPath]) },
            set: { state.profile[keyPath: keyPath] = $0.minutesSinceMidnight }),
                   displayedComponents: .hourAndMinute)
    }
}

/// Edit one usual activity: what, how long, and how far.
struct PresetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var preset: ActivityPreset
    var onSave: (ActivityPreset) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("Activity", selection: $preset.kind) {
                    ForEach(WorkoutKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                Stepper(value: $preset.minutes, in: 5...240, step: 5) {
                    LabeledContent("Duration", value: "\(preset.minutes) min")
                }
                if ActivityPreset.hasDistance(preset.kind) {
                    Stepper(value: Binding(get: { preset.distanceKm ?? 0 },
                                           set: { preset.distanceKm = $0 > 0 ? $0 : nil }),
                            in: 0...100, step: 0.5) {
                        LabeledContent("Distance", value: preset.distanceKm.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) km" } ?? "None")
                    }
                }
                Section {
                    TextField(preset.title, text: $preset.name)
                } header: {
                    Text("Name (optional)")
                } footer: {
                    Text("Shown on the widget button, e.g. \"Gym · 3–4 exercises\".")
                }
            }
            .navigationTitle("Usual activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if !ActivityPreset.hasDistance(preset.kind) { preset.distanceKm = nil }
                        onSave(preset)
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Breakfast, lunch, dinner and a snack as you usually have them; each is estimated once by the food AI.
struct UsualDayEditor: View {
    @Environment(AppState.self) private var state
    @State private var day = UsualDay.empty
    @State private var estimating: String?

    var body: some View {
        Form {
            ForEach($day.meals) { $meal in
                Section(MealType(rawValue: meal.type)?.title ?? meal.type.capitalized) {
                    TextField(placeholder(meal.type), text: $meal.text, axis: .vertical)
                    if estimating == meal.type {
                        ProgressView()
                    } else if meal.isSet {
                        Text("\(meal.calories) kcal · \(meal.protein) g protein · \(meal.carbs) g carbs · \(meal.fat) g fat")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !meal.text.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button(meal.isSet ? "Estimate again" : "Estimate calories") { Task { await estimate(meal.type) } }
                    }
                }
            }
            Section {
                LabeledContent("Usual day", value: "\(day.calories.formatted()) kcal")
                LabeledContent("Your plan", value: "\(state.plan.calories.formatted()) kcal")
            } footer: {
                Text("Leave a meal empty if you usually skip it.")
            }
        }
        .navigationTitle("Usual day of food")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var saved = day
                    // Keep counting from when it was first set; a first usual day starts today.
                    saved.since = state.usualDay?.since ?? Calendar.current.startOfDay(for: .now)
                    state.usualDay = saved
                }
                .disabled(!day.isSet || estimating != nil || day == state.usualDay)
            }
        }
        .onAppear { if let usual = state.usualDay { day = usual } }
    }

    private func placeholder(_ type: String) -> String {
        switch type {
        case "breakfast": "e.g. Yogurt with berries and a coffee"
        case "lunch": "e.g. Chicken, rice and salad"
        case "dinner": "e.g. Salmon with potatoes"
        default: "e.g. An apple and some nuts"
        }
    }

    private func estimate(_ type: String) async {
        guard let i = day.meals.firstIndex(where: { $0.type == type }) else { return }
        let text = day.meals[i].text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        estimating = type
        let (results, _) = await state.analyzeFood(text)
        let items = results.flatMap(\.items)
        day.meals[i].calories = items.reduce(0) { $0 + $1.calories }
        day.meals[i].protein = items.reduce(0) { $0 + $1.protein }
        day.meals[i].carbs = items.reduce(0) { $0 + $1.carbs }
        day.meals[i].fat = items.reduce(0) { $0 + $1.fat }
        if !results.isEmpty {
            day.meals[i].healthScore = results.reduce(0) { $0 + $1.healthScore } / results.count
        }
        estimating = nil
    }
}
