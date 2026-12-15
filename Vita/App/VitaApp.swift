import SwiftUI

@main
struct VitaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var state = AppState.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Appearance.key, store: AppGroup.defaults) private var appearance = Appearance.system

    var body: some Scene {
        WindowGroup {
            Group {
                if ProcessInfo.processInfo.arguments.contains("-widgetGallery") {
                    WidgetGalleryView()
                } else if state.hasOnboarded {
                    MainView()
                        .transition(.opacity)
                } else {
                    OnboardingFlow()
                        .transition(.opacity)
                }
            }
            .animation(.smooth, value: state.hasOnboarded)
            .environment(state)
            // The AI features subscription (voice + AI food logging) is known before any log sheet opens.
            .task { await state.pro.load() }
            // Set on the windows rather than with preferredColorScheme, which doesn't reliably go back to System.
            .onAppear { applyAppearance() }
            .onChange(of: appearance) { _, _ in
                applyAppearance()
                SharedStore.reloadWidgets()
            }
            // vita://log-food from the Food widget's mic button.
            .onOpenURL { url in
                if url.host == "log-food" { state.openVoiceLog(nil) }
                if url.host == "dishes" { state.showDishes = true }
            }
            .tint(Palette.ink)
            .onChange(of: scenePhase) { _, phase in
                guard state.hasOnboarded else { return }
                switch phase {
                case .active:
                    applyAppearance()
                    state.reloadShared()
                    Task {
                        await state.pro.refresh()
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

    private func applyAppearance() {
        let style = (Appearance.launchOverride ?? appearance).uiStyle
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

enum MainTab: Hashable {
    case home, stats, you, add
}

struct MainView: View {
    @Environment(AppState.self) private var state
    @State private var tab = MainTab.home
    @State private var addSheet: AddSheet?

    private enum AddSheet: Identifiable, Equatable {
        case chooser
        case log(LogKind)
        var id: String {
            switch self {
            case .chooser: "chooser"
            case .log(let kind): kind.rawValue
            }
        }
    }

    /// The "+" tab never becomes the selected tab: picking it opens the chooser.
    private var selection: Binding<MainTab> {
        Binding(get: { tab }, set: { new in
            if new == .add { addSheet = .chooser } else { tab = new }
        })
    }

    var body: some View {
        tabs
            .sensoryFeedback(trigger: addSheet) { _, new in new == nil ? nil : .impact(weight: .light) }
            .sensoryFeedback(.selection, trigger: tab)
            .sensoryFeedback(.success, trigger: state.entriesLogged)
            .sheet(item: $addSheet) { sheet in
                switch sheet {
                case .chooser: AddChooserSheet { addSheet = .log($0) }
                case .log(let kind): LogSheet(kind: kind)
                }
            }
            .onChange(of: state.pendingVoiceLog) { _, request in
                if request != nil { addSheet = nil; tab = .home }
            }
            .onChange(of: state.pendingWorkoutLog) { _, open in
                if open { addSheet = nil; tab = .home }
            }
            .sheet(isPresented: Binding(get: { state.showDishes }, set: { state.showDishes = $0 })) {
                NavigationStack { DishesView() }
            }
    }

    /// iOS 27 only sets a tab apart from the others with `.prominent`; iOS 26 does it with `.search`.
    @available(iOS 18, *)
    private var addRole: TabRole {
        #if compiler(>=6.4) // Xcode 27
        if #available(iOS 27, *) { return .prominent }
        #endif
        return .search
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 26, *) {
            TabView(selection: selection) {
                Tab("Home", systemImage: "house.fill", value: MainTab.home) { TodayView() }
                Tab("Stats", systemImage: "chart.xyaxis.line", value: MainTab.stats) { StatsView() }
                Tab("You", systemImage: "person.fill", value: MainTab.you) { ProfileView() }
                // The separate round slot on the right of the tab bar, used as a solid "+".
                Tab(value: MainTab.add, role: addRole) { Palette.background } label: {
                    Label { Text("Add") } icon: { Image(uiImage: .addSymbol) }
                }
            }
        } else {
            TabView(selection: selection) {
                TodayView()
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(MainTab.home)
                StatsView()
                    .tabItem { Label("Stats", systemImage: "chart.xyaxis.line") }
                    .tag(MainTab.stats)
                ProfileView()
                    .tabItem { Label("You", systemImage: "person.fill") }
                    .tag(MainTab.you)
                Palette.background
                    .tabItem { Label { Text("Add") } icon: { Image(uiImage: .addTabIcon) } }
                    .tag(MainTab.add)
                    .accessibilityLabel("Add food, workout or sleep")
            }
        }
    }
}

private extension UIImage {
    /// The same solid "+" for the separate slot of iOS 26+. A symbol, because the system enlarges
    /// what's there and a drawn bitmap comes out blurry.
    static let addSymbol: UIImage = {
        // The "+" is cut out of the circle, so it shows the light (or dark) glass behind it.
        let config = UIImage.SymbolConfiguration(pointSize: 48, weight: .semibold)
        return UIImage(systemName: "plus.circle.fill", withConfiguration: config)?
            .withTintColor(Palette.inkUI, renderingMode: .alwaysOriginal) ?? addTabIcon
    }()

    /// Solid ink circle with a contrasting "+" for the pre-iOS 26 tab bar, with a light and a dark version.
    static let addTabIcon: UIImage = {
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            asset.register(addIcon(circle: Palette.inkUI.resolvedColor(with: traits),
                                   plus: Palette.onInkUI.resolvedColor(with: traits)),
                           with: traits)
        }
        return asset.image(with: .current).withRenderingMode(.alwaysOriginal)
    }()

    private static func addIcon(circle: UIColor, plus plusColor: UIColor) -> UIImage {
        let size = CGSize(width: 34, height: 34)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            circle.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
            let plus = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .bold))?
                .withTintColor(plusColor, renderingMode: .alwaysOriginal)
            if let plus {
                plus.draw(in: CGRect(x: (size.width - plus.size.width) / 2, y: (size.height - plus.size.height) / 2,
                                     width: plus.size.width, height: plus.size.height))
            }
        }
        return image.withRenderingMode(.alwaysOriginal)
    }
}
