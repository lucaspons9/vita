import SwiftUI

/// The floating "+": log food, a workout or sleep for `day`.
struct AddMenuButton: View {
    var day: Date = .now
    @Environment(AppState.self) private var state
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case food, workout, sleep
        var id: String { rawValue }
    }

    var body: some View {
        Menu {
            Button { sheet = .sleep } label: { Label("Sleep", systemImage: "moon.fill") }
            Button { sheet = .workout } label: { Label("Workout", systemImage: "figure.run") }
            Button { sheet = .food } label: { Label("Food", systemImage: "fork.knife") }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 66, height: 66)
                .background(Circle().fill(Palette.ink))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Add food, workout or sleep")
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .sensoryFeedback(.impact, trigger: sheet)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .food:
                VoiceLogSheet(day: day)
            case .workout:
                WorkoutLogSheet(day: day).workoutSheetStyle()
            case .sleep:
                SleepCheckInSheet(day: day).sleepSheetStyle()
            }
        }
    }
}

extension View {
    func workoutSheetStyle() -> some View {
        presentationDetents([.fraction(0.9), .large]).presentationDragIndicator(.visible).presentationBackground(.white)
    }

    func sleepSheetStyle() -> some View {
        presentationDetents([.fraction(0.6)]).presentationBackground(.white)
    }
}
