import SwiftUI

struct SleepCheckInSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var hours: Double = 7.5
    @State private var quality: SleepQuality?

    var body: some View {
        VStack(spacing: 22) {
            Text("How long did you sleep?")
                .font(.system(size: 24, weight: .bold))
                .padding(.top, 28)

            HStack(spacing: 28) {
                stepButton("minus") { hours = max(hours - 0.25, 2) }
                Text(Coach.formatHours(hours))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .frame(minWidth: 150)
                stepButton("plus") { hours = min(hours + 0.25, 14) }
            }
            .sensoryFeedback(.selection, trigger: hours)

            HStack(spacing: 10) {
                ForEach(SleepQuality.allCases, id: \.self) { q in
                    Button { quality = quality == q ? nil : q } label: {
                        Text(q.title)
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .foregroundStyle(quality == q ? .white : Palette.ink)
                            .background(Capsule().fill(quality == q ? Palette.sleep : Palette.card))
                    }
                    .buttonStyle(PressableStyle())
                }
            }

            Spacer(minLength: 0)

            Button("Save") {
                state.logSleep(hours: hours, quality: quality)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .onAppear {
            hours = state.suggestedSleepHours
            quality = state.todaySleepLog?.quality
        }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 52, height: 52)
                .background(Circle().fill(Palette.card))
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(Palette.ink)
    }
}
