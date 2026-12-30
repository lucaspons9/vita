import SwiftUI

/// What a log sheet can record. The "+" menus offer only `addable`.
enum LogKind: String, Identifiable, CaseIterable {
    case food, workout, sleep
    var id: String { rawValue }

    /// Sleep is left out: it comes from the band, or is logged from the sleep screens and reminder.
    static let addable: [LogKind] = [.food, .workout]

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
}

/// The floating "+" inside a day: log food or a workout for `day`.
struct AddMenuButton: View {
    var day: Date = .now
    @State private var sheet: LogKind?

    var body: some View {
        Menu {
            ForEach(LogKind.addable.reversed()) { kind in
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
        .accessibilityLabel("Add food or workout")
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
        case .workout: WorkoutLogSheet(day: day)
        case .sleep: SleepCheckInSheet(day: day)
        }
    }
}

/// Tab bar "+": two Liquid Glass buttons that bloom above the "+" slot, over a dimmed screen.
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
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(LogKind.addable) { kind in
                Button { pick(kind) } label: { Text(kind.title) }
                    .buttonStyle(AddOptionStyle())
                    .accessibilityLabel("Log \(kind.title.lowercased())")
            }
        }
    }

    private func pick(_ kind: LogKind) {
        close()
        onPick(kind)
    }

    private func close() {
        withAnimation(.bouncy(duration: 0.4)) { isOpen = false }
    }
}

/// One glass capsule of the add menu: just the word. Held down, it swells and inverts.
private struct AddOptionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(pressed ? Palette.onInk : Palette.ink)
            .frame(width: 164, height: 54)
            .contentShape(Capsule())
            .vitaGlass(in: Capsule(), tint: pressed ? Palette.ink : nil, interactive: true)
            .scaleEffect(pressed ? 1.06 : 1)
            .animation(.bouncy(duration: 0.3), value: pressed)
            .sensoryFeedback(.selection, trigger: pressed) { _, down in down }
    }
}

extension View {
    /// Food, workout and sleep open the same way: same height, grabber and background.
    func logSheetStyle() -> some View {
        presentationDetents([.fraction(0.9), .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Palette.background)
    }
}
