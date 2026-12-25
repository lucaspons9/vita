import SwiftUI

/// What the "+" can log.
enum LogKind: String, Identifiable, CaseIterable, Codable {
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

/// Tab bar "+": three Liquid Glass buttons that bloom above the "+" slot, over a dimmed screen.
struct AddGlassMenu: View {
    @Binding var isOpen: Bool
    var onPick: (LogKind) -> Void

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if isOpen {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                    .transition(.opacity)
                    .accessibilityHidden(true)

                options
                    .padding(.trailing, 16)
                    .padding(.bottom, 88)
                    .transition(.scale(scale: 0.4, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .animation(.bouncy(duration: 0.45, extraBounce: 0.1), value: isOpen)
        .allowsHitTesting(isOpen)
    }

    private var options: some View {
        glassContainer {
            VStack(alignment: .trailing, spacing: 14) {
                ForEach(LogKind.allCases) { kind in
                    Button { pick(kind) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: kind.symbol)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(kind.color)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(kind.color.opacity(0.18)))
                            Text(kind.title)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                            Spacer(minLength: 12)
                        }
                        .padding(.leading, 10).padding(.trailing, 20)
                        .frame(width: 230, height: 64)
                        .contentShape(Capsule())
                        .vitaGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Log \(kind.title.lowercased())")
                }
            }
        }
    }

    @ViewBuilder
    private func glassContainer<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 14) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }

    private func pick(_ kind: LogKind) {
        close()
        onPick(kind)
    }

    private func close() {
        withAnimation(.bouncy(duration: 0.4)) { isOpen = false }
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
