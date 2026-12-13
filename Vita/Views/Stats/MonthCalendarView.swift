import SwiftUI

/// Month calendar (Monday first) with three dots under each day: sleep, move and food.
struct MonthCalendarView: View {
    @Binding var selection: Date?
    var marksFor: (Date) -> Insights.DayMarks?
    /// Earliest month you can go back to (defaults to the current month).
    var earliest: Date = .now
    var onSelectDay: (Date) -> Void = { _ in }

    @State private var month = Calendar.vita.startOfMonth(for: .now)
    @State private var forward = true

    private let cal = Calendar.vita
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
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.surface))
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
                        marks: day <= cal.startOfDay(for: .now) && cal.isDate(day, equalTo: month, toGranularity: .month) ? marksFor(day) : nil) {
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
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.surface))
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
    var marks: Insights.DayMarks?
    var action: () -> Void

    var body: some View {
        let tappable = inMonth && !isFuture
        Button(action: action) {
            VStack(spacing: 3) {
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 14, weight: isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                HStack(spacing: 2) {
                    MarkDot(mark: marks?.sleep, color: Palette.sleep, size: 5, inverted: isSelected)
                    MarkDot(mark: marks?.move, color: Palette.steps, size: 5, inverted: isSelected)
                    MarkDot(mark: marks?.food, color: Palette.food, size: 5, inverted: isSelected)
                }
            }
            .foregroundStyle(isSelected ? Palette.onInk : (tappable ? Palette.ink : Palette.secondary.opacity(0.55)))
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
        guard let marks else { return date }
        return "\(date). Sleep \(marks.sleep.spoken), move \(marks.move.spoken), food \(marks.food.spoken)"
    }
}

/// One status dot: filled when the goal was met, faint when missed, outlined while today is open.
struct MarkDot: View {
    var mark: Insights.Mark?
    var color: Color
    var size: CGFloat = 8
    /// On a dark background.
    var inverted = false

    var body: some View {
        let tint = inverted ? Palette.onInk : color
        Group {
            switch mark {
            case .met: Circle().fill(tint)
            case .missed: Circle().fill(tint.opacity(0.25))
            case .pending: Circle().stroke(tint, lineWidth: max(size / 5, 1.2))
            case .noData: Circle().stroke(Palette.secondary.opacity(0.3), lineWidth: max(size / 6, 1))
            case nil: Color.clear
            }
        }
        .frame(width: size, height: size)
    }
}

/// This month's best and worst day, with their three marks. Tap one to open that day.
struct BestWorstCard: View {
    var best: Insights.DayHighlight
    var worst: Insights.DayHighlight
    var marks: [Date: Insights.DayMarks]
    var onTap: (Date) -> Void

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                row(label: "Best day", best)
                Divider().overlay(Palette.stroke)
                row(label: "Worst day", worst)
            }
        }
    }

    private func row(label: String, _ h: Insights.DayHighlight) -> some View {
        let m = marks[Calendar.vita.startOfDay(for: h.day.date)]
        return Button { onTap(h.day.date) } label: {
            HStack(spacing: 12) {
                VStack(spacing: 4) {
                    MarkDot(mark: m?.sleep, color: Palette.sleep, size: 8)
                    MarkDot(mark: m?.move, color: Palette.steps, size: 8)
                    MarkDot(mark: m?.food, color: Palette.food, size: 8)
                }
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.card))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(label) · \(h.day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                        .font(.system(size: 15, weight: .semibold))
                    Text(h.reason).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
            }
            .foregroundStyle(Palette.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

extension Insights.Mark {
    var spoken: String {
        switch self {
        case .met: "goal met"
        case .missed: "missed"
        case .noData: "not logged"
        case .pending: "in progress"
        }
    }
}

extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        self.date(from: dateComponents([.year, .month], from: date)) ?? startOfDay(for: date)
    }
}
