import SwiftUI

/// What the "+" can log.
enum LogKind: String, Identifiable, CaseIterable {
    case food, workout, sleep
    var id: String { rawValue }

    var title: String {
        switch self {
        case .food: "Food"
        case .workout: "Workout"
        case .sleep: "Sleep"
        }
    }

    var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .workout: "figure.run"
        case .sleep: "moon.fill"
        }
    }

    var color: Color {
        switch self {
        case .food: Palette.food
        case .workout: Palette.steps
        case .sleep: Palette.sleep
        }
    }
}

/// The floating "+" inside a day: log food, a workout or sleep for `day`.
struct AddMenuButton: View {
    var day: Date = .now
    @State private var sheet: LogKind?

    var body: some View {
        Menu {
            ForEach(LogKind.allCases.reversed()) { kind in
                Button { sheet = kind } label: { Label(kind.title, systemImage: kind.symbol) }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Palette.onInk)
                .frame(width: 66, height: 66)
                .background(Circle().fill(Palette.ink))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Add food, workout or sleep")
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .sensoryFeedback(trigger: sheet) { _, new in new == nil ? nil : .impact(weight: .light) }
        .sheet(item: $sheet) { LogSheet(kind: $0, day: day) }
    }
}

/// The sheet that logs one kind of entry for `day`.
struct LogSheet: View {
    var kind: LogKind
    var day: Date = .now

    var body: some View {
        switch kind {
        case .food: VoiceLogSheet(day: day)
        case .workout: WorkoutLogSheet(day: day).workoutSheetStyle()
        case .sleep: SleepCheckInSheet(day: day).sleepSheetStyle()
        }
    }
}

/// Tab bar "+": a small chooser, then the chosen log sheet.
struct AddChooserSheet: View {
    var onPick: (LogKind) -> Void

    var body: some View {
        VStack(spacing: 10) {
            ForEach(LogKind.allCases) { kind in
                Button { onPick(kind) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(kind.color)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(kind.color.opacity(0.12)))
                        Text(kind.title).font(.system(size: 17, weight: .semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Palette.card))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(260)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Palette.background)
    }
}

extension View {
    func workoutSheetStyle() -> some View {
        presentationDetents([.fraction(0.9), .large]).presentationDragIndicator(.visible).presentationBackground(Palette.background)
    }

    func sleepSheetStyle() -> some View {
        presentationDetents([.fraction(0.6)]).presentationBackground(Palette.background)
    }
}
