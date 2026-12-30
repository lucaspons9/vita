import SwiftUI

/// The pages under You, in the order they're listed.
enum YouPage: Hashable {
    case goals, about, activities, notifications, band, appearance, ai, data
}

/// You: a short list, each row its own page.
struct ProfileView: View {
    @Environment(AppState.self) private var state
    @State private var path: [YouPage] = []
    @AppStorage(Appearance.key, store: AppGroup.defaults) private var appearance = Appearance.system

    var body: some View {
        NavigationStack(path: $path) {
            List {
                row(.goals, "Goals", "target", id: "you-goals")
                row(.about, "About you", "person.text.rectangle", id: "about-you")
                row(.activities, "Your activities", "figure.run", id: "you-activities")
                row(.notifications, "Notifications", "bell", id: "notifications",
                    value: state.reminders.contains(where: \.enabled)
                        ? "\(state.reminders.filter(\.enabled).count) on" : "Off")
                row(.band, "Band", "applewatch.side.right", id: "you-band")
                row(.appearance, "Appearance", "circle.lefthalf.filled", id: "you-appearance", value: appearance.title)
                row(.ai, "AI and subscription", "sparkles", id: "you-ai")
                row(.data, "Data and privacy", "hand.raised", id: "you-data")
            }
            .navigationTitle("You")
            .navigationDestination(for: YouPage.self) { page in
                switch page {
                case .goals: GoalsView()
                case .about: AboutYouView()
                case .activities: ActivitiesView()
                case .notifications: NotificationsView()
                case .band: BandDeviceView()
                case .appearance: AppearanceView()
                case .ai: AISettingsView()
                case .data: DataPrivacyView()
                }
            }
            // The widget asks to add an activity: go to that page, which opens the editor.
            .onChange(of: state.pendingAddActivity, initial: true) { _, open in
                guard open, path != [.activities] else { return }
                // No push animation, so the editor's sheet isn't presented in the middle of one.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { path = [.activities] }
            }
        }
    }

    private func row(_ page: YouPage, _ title: String, _ symbol: String, id: String, value: String = "") -> some View {
        NavigationLink(value: page) {
            LabeledContent {
                Text(value)
            } label: {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: symbol).foregroundStyle(Palette.ink)
                }
            }
        }
        .accessibilityIdentifier(id)
    }
}
