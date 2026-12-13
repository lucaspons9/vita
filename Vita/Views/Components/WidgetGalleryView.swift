import SwiftUI

/// Launch with `-demo -widgetGallery` to see the Home Screen widgets at their real size,
/// rendered with the same views the widget extension uses (for screenshots).
struct WidgetGalleryView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let snapshot = state.widgetSnapshot
        var noUsual = snapshot
        noUsual.usualDaySet = false
        noUsual.usualCaloriesToday = 0
        return ScrollView {
            VStack(spacing: 18) {
                Text("Widgets").font(.system(size: 28, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                tile { SleepWidgetView(snapshot: snapshot, hours: snapshot.lastNight, edited: false) }
                tile { ActivityWidgetView(snapshot: snapshot, presets: state.activityPresets) }
                tile { FoodWidgetView(snapshot: snapshot, percent: state.foodPercentToday) }
                Text("Before anything is set up").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
                tile { ActivityWidgetView(snapshot: snapshot, presets: []) }
                tile { FoodWidgetView(snapshot: noUsual, percent: 0) }
            }
            .padding(20)
        }
        .background(LinearGradient(colors: [Palette.sleep.opacity(0.35), Palette.food.opacity(0.3)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
    }

    /// systemMedium on a 6.3" iPhone: 364 × 170 pt, 16 pt content margins.
    private func tile<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(16)
            .frame(width: 364, height: 170)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }
}
