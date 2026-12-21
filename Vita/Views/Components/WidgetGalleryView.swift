import SwiftUI

/// Launch with `-demo -widgetGallery` to see the Home Screen widgets at their real size,
/// rendered with the same views the widget extension uses (for screenshots).
struct WidgetGalleryView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let snapshot = state.widgetSnapshot
        let presetsDone = Set(state.activityPresets.filter { state.presetDone($0) }.map(\.id))
        return ScrollView {
            VStack(spacing: 18) {
                Text("Widgets").font(.system(size: 28, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                tile(170, wash: true) { QuickLogWidgetView(snapshot: snapshot, presets: state.activityPresets, done: presetsDone) }
                caption("No activities saved")
                tile(170, wash: true) { QuickLogWidgetView(snapshot: snapshot, presets: []) }
                caption("One activity saved")
                tile(170, wash: true) { QuickLogWidgetView(snapshot: snapshot, presets: Array(state.activityPresets.prefix(1))) }
                tile(170) { FoodWidgetView(snapshot: snapshot) }
                caption("Quick log mini")
                miniTile { QuickLogMiniView(snapshot: snapshot, presets: state.activityPresets, done: presetsDone).environment(\.colorScheme, .dark) }
            }
            .padding(20)
        }
        .background(LinearGradient(colors: [Palette.sleep.opacity(0.35), Palette.food.opacity(0.3)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Small widget on a 6.3" iPhone: 158 × 158 pt, 16 pt margins.
    private func miniTile<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return content()
            .padding(16)
            .frame(width: 158, height: 158)
            .background { NightBackground().clipShape(shape) }
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Medium (170 pt) and large (382 pt) widgets on a 6.3" iPhone are 364 pt wide, with 16 pt margins.
    private func tile<V: View>(_ height: CGFloat, wash: Bool = false, @ViewBuilder _ content: () -> V) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return content()
            .padding(16)
            .frame(width: 364, height: height)
            .background {
                if wash { WidgetWash().clipShape(shape) } else { shape.fill(Palette.surface) }
            }
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
    }
}
