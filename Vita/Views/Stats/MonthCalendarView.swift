import SwiftUI

/// Month calendar in the style of shadcn/ui's Calendar, with a dot under each past day coloured by its Vita Score.
struct MonthCalendarView: View {
    @Binding var selection: Date?
    var scoreFor: (Date) -> Int?
    /// Earliest month you can go back to (defaults to the current month).
    var earliest: Date = .now
    var onSelectDay: (Date) -> Void = { _ in }

    @State private var month = Calendar.current.startOfMonth(for: .now)
    @State private var forward = true

    private let cal = Calendar.current
    private var firstMonth: Date { min(cal.startOfMonth(for: earliest), lastMonth) }
    private var lastMonth: Date { cal.startOfMonth(for: .now) }
    private var canGoBack: Bool { month > firstMonth }
    private var canGoForward: Bool { month < lastMonth }

    var body: some View {
        VStack(spacing: 12) {
            header
            weekdayRow
            grid
                .id(month)
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.stroke, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height), abs(value.translation.width) > 40 else { return }
                    step(value.translation.width < 0 ? 1 : -1)
                }
        )
        .sensoryFeedback(.selection, trigger: month)
    }

    private func step(_ delta: Int) {
        guard let next = cal.date(byAdding: .month, value: delta, to: month), next >= firstMonth, next <= lastMonth else { return }
        forward = delta > 0
        withAnimation(.snappy(duration: 0.3)) { month = next }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            NavButton(systemName: "chevron.left", enabled: canGoBack) { step(-1) }
                .accessibilityLabel("Previous month")
            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText())
            Spacer()
            NavButton(systemName: "chevron.right", enabled: canGoForward) { step(1) }
                .accessibilityLabel("Next month")
        }
    }

    private var weekdayRow: some View {
        let symbols = cal.shortStandaloneWeekdaySymbols
        let ordered = (0..<7).map { symbols[($0 + cal.firstWeekday - 1) % 7] }
        return HStack(spacing: 0) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, s in
                Text(String(s.prefix(2)))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Grid

    private var grid: some View {
        let days = gridDays
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(days, id: \.self) { day in
                DayCell(day: day,
                        inMonth: cal.isDate(day, equalTo: month, toGranularity: .month),
                        isToday: cal.isDateInToday(day),
                        isFuture: day > cal.startOfDay(for: .now),
                        isSelected: selection.map { cal.isDate($0, inSameDayAs: day) } ?? false,
                        score: day < cal.startOfDay(for: .now) && cal.isDate(day, equalTo: month, toGranularity: .month) ? scoreFor(day) : nil) {
                    selection = day
                    onSelectDay(day)
                }
            }
        }
    }

    /// Whole weeks covering the month, including the muted days of the neighbouring months.
    private var gridDays: [Date] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let total = Int((Double(lead + range.count) / 7).rounded(.up)) * 7
        return (0..<total).compactMap { cal.date(byAdding: .day, value: $0 - lead, to: month) }
    }
}

private struct NavButton: View {
    var systemName: String
    var enabled: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(.white))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.stroke, lineWidth: 1))
                .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
    }
}

private struct DayCell: View {
    var day: Date
    var inMonth: Bool
    var isToday: Bool
    var isFuture: Bool
    var isSelected: Bool
    var score: Int?
    var action: () -> Void

    var body: some View {
        let tappable = inMonth && !isFuture
        Button(action: action) {
            VStack(spacing: 3) {
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 14, weight: isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                Circle()
                    .fill(score.map { isSelected ? Color.white : ScoreBand.color(for: $0) } ?? .clear)
                    .frame(width: 5, height: 5)
            }
            .foregroundStyle(isSelected ? .white : (tappable ? Palette.ink : Palette.secondary.opacity(0.55)))
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .padding(.top, 5)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Palette.ink : (isToday ? Palette.track : .clear))
            }
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(PressableStyle())
        .disabled(!tappable)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityText: String {
        let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return score.map { "\(date), Vita Score \($0)" } ?? date
    }
}

/// Traffic-light colour for a Vita Score.
enum ScoreBand {
    static func color(for score: Int) -> Color {
        switch score {
        case 80...: Palette.steps
        case 60..<80: Palette.carbs
        default: Palette.protein
        }
    }
}

extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        self.date(from: dateComponents([.year, .month], from: date)) ?? startOfDay(for: date)
    }
}
