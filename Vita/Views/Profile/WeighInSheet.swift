import SwiftUI

/// Opened by the weigh-in reminder.
struct WeighInSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var kg = 0.0

    var body: some View {
        NavigationStack {
            Form {
                Stepper(value: $kg, in: 35...200, step: 0.5) {
                    LabeledContent("Weight", value: state.profile.usesMetric
                                   ? String(format: "%.1f kg", kg)
                                   : "\(Int((kg * 2.20462).rounded())) lbs")
                }
            }
            .navigationTitle("Weigh in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        state.logWeight(kg)
                        dismiss()
                    }
                }
            }
            .onAppear { kg = state.profile.weightKg }
        }
    }
}
