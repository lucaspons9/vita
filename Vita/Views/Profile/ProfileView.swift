import StoreKit
import SwiftUI

struct ProfileView: View {
    @Environment(AppState.self) private var state
    @State private var confirmReset = false
    @State private var showPaywall = false
    @State private var showAvoid = false
    @State private var editing: ActivityPreset?
    @AppStorage(Appearance.key, store: AppGroup.defaults) private var appearance = Appearance.system

    var body: some View {
        @Bindable var state = state
        let plan = state.plan
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Calories", value: "\(plan.calories.formatted()) kcal a day")
                    LabeledContent("Protein · Carbs · Fat", value: "\(plan.protein) · \(plan.carbs) · \(plan.fat) g")
                    LabeledContent("Walking", value: "\(formatMeters(plan.walkMeters)) a day")
                    LabeledContent("Sleep", value: Coach.formatHours(plan.sleepHours))
                    if state.focusSleep {
                        LabeledContent("Workouts", value: "\(plan.weeklyActiveMinutes) min a week")
                    } else {
                        Picker("Workouts", selection: Binding(
                            get: { state.profile.weeklyActiveGoal ?? Plan.recommendedActiveMinutes(for: state.profile) },
                            set: { state.profile.weeklyActiveGoal = $0 }
                        )) {
                            ForEach(Plan.activeMinuteOptions, id: \.self) { Text("\($0) min a week").tag($0) }
                        }
                    }
                } header: {
                    Text("Your goals")
                } footer: {
                    Text(state.focusSleep
                         ? "Busy week is on, so walking and workouts are lower and sleep is longer. Switch it off from Home."
                         : "Worked out from the details below. Workouts you can set yourself.")
                }

                Section {
                    Picker("Goal", selection: $state.profile.goal) {
                        ForEach(Goal.allCases) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $state.profile.weightKg, in: 35...200, step: 0.5) {
                        LabeledContent("Weight", value: state.profile.usesMetric
                                       ? String(format: "%.1f kg", state.profile.weightKg)
                                       : "\(Int((state.profile.weightKg * 2.20462).rounded())) lbs")
                    }
                    Picker("Day to day", selection: $state.profile.activity) {
                        ForEach(Activity.allCases) { Text($0.dailyTitle).tag($0) }
                    }
                } header: {
                    Text("About you")
                } footer: {
                    Text("How active you are sets your calories and walking goal.")
                }

                Section {
                    time("Wake up", \.wakeMinutes)
                    time("Bedtime", \.bedMinutes)
                } header: {
                    Text("Sleep schedule")
                } footer: {
                    Text("Nights you don't adjust count as this: \(Coach.formatHours(state.usualSleepHours)).")
                }

                Section {
                    if !state.profile.avoidFoods.isEmpty {
                        FlowLayout(spacing: 8) {
                            ForEach(state.profile.avoidFoods, id: \.self) { food in
                                FoodChip(name: food) {
                                    withAnimation { state.profile.avoidFoods.removeAll { $0 == food } }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button { showAvoid = true } label: {
                        Label(state.profile.avoidFoods.isEmpty ? "Dictate foods you don't eat" : "Add more by voice",
                              systemImage: "mic.fill")
                    }
                    .accessibilityIdentifier("dictate-avoid")
                } header: {
                    Text("Foods you don't eat")
                } footer: {
                    Text("Allergies, diets or dislikes. Next up never suggests them.")
                }

                Section {
                    ForEach(state.activityPresets) { preset in
                        Button { editing = preset } label: {
                            Label(preset.title, systemImage: preset.kind.symbol)
                                .foregroundStyle(Palette.ink)
                        }
                    }
                    .onDelete { state.activityPresets.remove(atOffsets: $0) }
                    .onMove { state.activityPresets.move(fromOffsets: $0, toOffset: $1) }
                    if state.activityPresets.count < 8 {
                        Button("Add an activity", systemImage: "plus") {
                            editing = ActivityPreset(kind: state.activityPresets.isEmpty ? .run : .gym, minutes: 30)
                        }
                    }
                } header: {
                    Text("Your usual activities")
                } footer: {
                    Text(state.activityPresets.count > 2
                         ? "The first two show on the Quick log widget. To show others, hold the widget and tap Edit Widget."
                         : "Log them in one tap from the Quick log widget on your Home Screen.")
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
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("At most one a day: a short summary of your day, so you can fix anything that's off.")
                }

                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Display")
                } footer: {
                    Text("System follows your iPhone's Light or Dark setting. Widgets follow this too.")
                }

                Section {
                    if state.pro.isPro {
                        LabeledContent("Subscription", value: "Active")
                        Button("Manage subscription") { Task { await showManageSubscriptions() } }
                    } else {
                        Button("Subscribe") { showPaywall = true }
                    }
                    NavigationLink { OwnKeyView() } label: {
                        LabeledContent("Your own OpenAI key", value: state.ownOpenAIKey.map(OwnKeyView.masked) ?? "Not set")
                    }
                    if !state.pro.isPro {
                        Button("Restore purchases") { Task { await state.pro.restore() } }
                    }
                    if let problem = state.ownKeyProblem, !state.pro.isPro {
                        Text(problem.message).font(.system(size: 13)).foregroundStyle(Palette.protein)
                    } else if let error = state.pro.lastError, !state.aiUnlocked {
                        Text(error).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    }
                } header: {
                    Text("AI features")
                } footer: {
                    Text(aiFooter)
                }

                Section {
                    if state.healthConnected {
                        LabeledContent("Apple Health", value: "Connected")
                    } else {
                        Button("Connect Apple Health") { Task { await state.connectHealth() } }
                    }
                    Toggle("AI estimates (OpenAI)", isOn: Binding(
                        get: { state.aiConsent }, set: { state.aiConsentAsked = true; state.aiConsent = $0 }))
#if DEBUG
                    NavigationLink("Band test") { BandTestView() }
#endif
                    Link("Privacy policy", destination: Links.privacy)
                    Link("Terms of use", destination: Links.terms)
                    Button("Start over", role: .destructive) { confirmReset = true }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Walking distance comes from Apple Health. AI estimates sends your food descriptions to OpenAI. Start over erases everything on this iPhone, your OpenAI key included.")
                }
            }
            .navigationTitle("You")
            .sheet(isPresented: $showAvoid) { AvoidFoodsSheet() }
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
            .task { await state.pro.load() }
            .onChange(of: state.pendingAddActivity, initial: true) { _, open in
                guard open else { return }
                state.pendingAddActivity = false
                if state.activityPresets.count < 8 {
                    editing = ActivityPreset(kind: state.activityPresets.isEmpty ? .run : .gym, minutes: 30)
                }
            }
            .onChange(of: state.profile) { _, _ in state.refreshNudges() }
            .sensoryFeedback(.warning, trigger: confirmReset) { _, showing in showing }
            .confirmationDialog("Erase your data and redo onboarding?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Start over", role: .destructive) { state.resetAll() }
            }
        }
    }

    private var aiFooter: String {
        if state.pro.isPro { return "Log meals by voice, with AI calories and macros." }
        if state.ownOpenAIKey != nil { return "Log meals by voice, with AI calories and macros, using your OpenAI account." }
        return "Log meals by voice, with AI calories and macros: subscribe, or use your own OpenAI key and pay OpenAI directly. Without them, typed meals use a built-in food list."
    }

    /// Apple's sheet to change or cancel the subscription.
    private func showManageSubscriptions() async {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
        else { return }
        try? await AppStore.showManageSubscriptions(in: scene)
        await state.pro.refresh()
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
