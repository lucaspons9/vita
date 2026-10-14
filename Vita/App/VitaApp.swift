import SwiftUI

@main
struct VitaApp: App {
    @State private var state = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if state.hasOnboarded {
                    MainView()
                        .transition(.opacity)
                } else {
                    OnboardingFlow()
                        .transition(.opacity)
                }
            }
            .animation(.smooth, value: state.hasOnboarded)
            .environment(state)
            .preferredColorScheme(.light)
            .tint(Palette.ink)
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, state.hasOnboarded else { return }
                Task {
                    await state.refreshHealth()
                    state.refreshNudges()
                }
            }
        }
    }
}

struct MainView: View {
    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Today", systemImage: "circle.circle") }
            StatsView()
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }
            ProfileView()
                .tabItem { Label("You", systemImage: "person.fill") }
        }
    }
}
