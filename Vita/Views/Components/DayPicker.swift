import SwiftUI

/// Which day you're logging for: Today · Yesterday · the day before, or any of the last 30 days.
struct DayPicker: View {
    @Binding var day: Date
    @State private var showCalendar = false

    private static let maxDaysBack = 29

    private var cal: Calendar { .current }
    private var today: Date { cal.startOfDay(for: .now) }
    private var quickDays: [Date] { (0..<3).compactMap { cal.date(byAdding: .day, value: -$0, to: today) } }
    private var isQuickDay: Bool { quickDays.contains { cal.isDate($0, inSameDayAs: day) } }
    private var range: ClosedRange<Date> {
        (cal.date(byAdding: .day, value: -Self.maxDaysBack, to: today) ?? today)...today
    }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(quickDays, id: \.self) { d in
                chip(Self.label(for: d), selected: cal.isDate(d, inSameDayAs: day)) { day = d }
            }
            chip(isQuickDay ? nil : day.formatted(.dateTime.day().month(.abbreviated)), selected: !isQuickDay) {
                showCalendar = true
            }
            .accessibilityLabel("Pick a day")
            .popover(isPresented: $showCalendar) {
                DatePicker("Day", selection: Binding(get: { day }, set: { day = cal.startOfDay(for: $0); showCalendar = false }),
                           in: range, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Palette.ink)
                    .frame(width: 320)
                    .padding(12)
                    .presentationCompactAdaptation(.popover)
            }
        }
        .sensoryFeedback(.selection, trigger: day)
    }

    static func label(for day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated))
    }

    /// nil title shows the calendar icon.
    private func chip(_ title: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let title { Text(title) } else { Image(systemName: "calendar") }
            }
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .frame(maxWidth: title == nil ? 52 : .infinity)
            .frame(height: 38)
            .foregroundStyle(selected ? Palette.onInk : Palette.ink)
            .contentShape(Capsule())
            .vitaGlass(in: Capsule(), tint: selected ? Palette.ink : nil, interactive: true)
        }
        .buttonStyle(PressableStyle())
    }
}
