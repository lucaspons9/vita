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

/// Tab bar "+": one Liquid Glass panel of three rows that blooms above the "+" slot, over a dimmed screen.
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
        VStack(spacing: 0) {
            ForEach(LogKind.allCases) { kind in
                if kind != LogKind.allCases.first {
                    Divider().padding(.leading, 62)
                }
                Button { pick(kind) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 28)
                        Text(kind.title)
                            .font(.system(size: 18, weight: .semibold))
                        Spacer(minLength: 12)
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 20)
                    .frame(height: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Log \(kind.title.lowercased())")
            }
        }
        .frame(width: 220)
        .vitaGlass(in: RoundedRectangle(cornerRadius: 28), interactive: true)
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
        presentationDetents([.fraction(0.9), .large]).presentationDragIndicator(.visible).presentationBackground { GlassBackdrop() }
    }

    func sleepSheetStyle() -> some View {
        presentationDetents([.fraction(0.6)]).presentationBackground(Palette.background)
    }
}

/// Soft colour behind a sheet of glass buttons: on plain white, glass has nothing to show.
private struct GlassBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Palette.background
                blob(Palette.steps, w).position(x: w * 0.1, y: h * 0.28)
                blob(Palette.sleep, w).position(x: w * 0.95, y: h * 0.48)
                blob(Palette.food, w).position(x: w * 0.2, y: h * 0.78)
            }
        }
        .ignoresSafeArea()
    }

    private func blob(_ color: Color, _ width: CGFloat) -> some View {
        Circle().fill(color.opacity(0.5)).frame(width: width * 0.85).blur(radius: 60)
    }
}
