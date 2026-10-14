import SwiftUI

@main
struct VitaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var state = AppState.shared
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
                guard state.hasOnboarded else { return }
                switch phase {
                case .active:
                    Task {
                        await state.refreshHealth()
                        state.refreshNudges()
                    }
                case .background:
                    AppState.scheduleBackgroundRefresh()
                default:
                    break
                }
            }
        }
        .backgroundTask(.appRefresh(AppState.refreshTaskID)) {
            await AppState.shared.backgroundRefresh()
        }
    }
}

struct MainView: View {
    @Environment(AppState.self) private var state
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "circle.circle") }
                .tag(0)
            StatsView()
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }
                .tag(1)
            ProfileView()
                .tabItem { Label("You", systemImage: "person.fill") }
                .tag(2)
        }
        .onChange(of: state.pendingVoiceLog) { _, request in
            if request != nil { tab = 0 }
        }
        .onChange(of: state.pendingWorkoutLog) { _, open in
            if open { tab = 0 }
        }
    }
}
