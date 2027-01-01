import SwiftUI

/// You → Your activities: the usual ones, logged in one tap from the Quick log widget.
struct ActivitiesView: View {
    @Environment(AppState.self) private var state
    @State private var editing: ActivityPreset?

    var body: some View {
        @Bindable var state = state
        Form {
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
                    Button("Add an activity", systemImage: "plus") { editing = newPreset }
                }
            } footer: {
                Text(state.activityPresets.count > 2
                     ? "The first two show on the Quick log widget. To show others, hold the widget and tap Edit Widget."
                     : "Log them in one tap from the Quick log widget on your Home Screen.")
            }
            Section {
                Toggle("Suggest walks as workouts", isOn: $state.walkWorkouts)
            } footer: {
                Text("Vita asks about your runs. Turn this on to be asked about long walks too.")
            }
        }
        .navigationTitle("Your activities")
        .navigationBarTitleDisplayMode(.inline)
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
        .onChange(of: state.pendingAddActivity, initial: true) { _, open in
            guard open else { return }
            state.pendingAddActivity = false
            if state.activityPresets.count < 8 { editing = newPreset }
        }
    }

    private var newPreset: ActivityPreset {
        ActivityPreset(kind: state.activityPresets.isEmpty ? .run : .gym, minutes: 30)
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
