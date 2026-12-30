import SwiftUI

/// You → About you: what the recommended goals are worked out from, and the foods you don't eat.
struct AboutYouView: View {
    @Environment(AppState.self) private var state
    @State private var showAvoid = false

    var body: some View {
        @Bindable var state = state
        Form {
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
            } footer: {
                Text("These set your recommended goals. Goals you've changed yourself stay as they are.")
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
        }
        .navigationTitle("About you")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAvoid) { AvoidFoodsSheet() }
        .onChange(of: state.profile) { _, _ in state.refreshNudges() }
    }

    private func time(_ title: String, _ keyPath: WritableKeyPath<UserProfile, Int>) -> some View {
        DatePicker(title, selection: Binding(
            get: { .todayAt(minutes: state.profile[keyPath: keyPath]) },
            set: { state.profile[keyPath: keyPath] = $0.minutesSinceMidnight }),
                   displayedComponents: .hourAndMinute)
    }
}
