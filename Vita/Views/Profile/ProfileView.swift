import SwiftUI

struct ProfileView: View {
    @Environment(AppState.self) private var state
    @State private var confirmReset = false
    @State private var showPaywall = false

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
                    Toggle("Smart reminders", isOn: Binding(
                        get: { state.notificationsOn },
                        set: { on in
                            if on { Task { await state.enableNotifications() } } else { state.notificationsOn = false }
                        }))
                    if state.notificationsOn {
                        NavigationLink("Upcoming reminders") { UpcomingRemindersView() }
                    }
                    if state.healthConnected {
                        LabeledContent("Apple Health", value: "Connected")
                    } else {
                        Button("Connect Apple Health") { Task { await state.connectHealth() } }
                    }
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

struct UpcomingRemindersView: View {
    @State private var items: [NotificationManager.Upcoming] = []

    var body: some View {
        List {
            if items.isEmpty {
                Text("Nothing scheduled right now.").foregroundStyle(.secondary)
            }
            ForEach(items.prefix(15)) { r in
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(r.title).font(.body.weight(.semibold))
                    Text(r.body).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
        .navigationTitle("Upcoming reminders")
        .task { items = await NotificationManager.upcoming() }
    }
}
