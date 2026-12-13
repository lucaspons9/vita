import SwiftUI

/// Launch with `-demo -widgetGallery` to see the Home Screen widgets at their real size,
/// rendered with the same views the widget extension uses (for screenshots).
struct WidgetGalleryView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let snapshot = state.widgetSnapshot
        let done = Set(state.loggedMeals.filter { Calendar.current.isDateInToday($0.date) }
            .compactMap { m in m.dishID.map { SharedStore.dishKey($0, m.type) } })
        let columns = [MealType.breakfast, .lunch, .dinner].map { meal in
            DishColumn(meal: meal, dishes: Array(state.dishes.filter { $0.meal == meal }.prefix(5)))
        }
        let presetsDone = Set(state.activityPresets.filter { state.presetDone($0) }.map(\.id))
        return ScrollView {
            VStack(spacing: 18) {
                Text("Widgets").font(.system(size: 28, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                tile(170) { SleepWidgetView(snapshot: snapshot) }
                tile(170) { ActivityWidgetView(snapshot: snapshot, presets: state.activityPresets, done: presetsDone) }
                tile(170) { FoodWidgetView(snapshot: snapshot) }
                tile(382) { DishesWidgetView(snapshot: snapshot, columns: columns, done: done) }
                Text("Configured: breakfast and lunch only").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
                tile(382) { DishesWidgetView(snapshot: snapshot, columns: Array(columns.prefix(2)), done: done) }
                Text("Before anything is set up").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
                tile(170) { ActivityWidgetView(snapshot: snapshot, presets: []) }
                tile(382) { DishesWidgetView(snapshot: snapshot, columns: columns.map { DishColumn(meal: $0.meal, dishes: []) }, done: []) }
            }
            .padding(20)
        }
        .background(LinearGradient(colors: [Palette.sleep.opacity(0.35), Palette.food.opacity(0.3)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
    }

    /// Medium (170 pt) and large (382 pt) widgets on a 6.3" iPhone are 364 pt wide, with 16 pt margins.
    private func tile<V: View>(_ height: CGFloat, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(16)
            .frame(width: 364, height: height)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Palette.surface))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }
}
