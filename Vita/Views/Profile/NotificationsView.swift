import SwiftUI
import UserNotifications

/// You → Notifications: the reminder to log data and the daily check-in.
struct NotificationsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    /// Turned off for Vita in iPhone Settings, so nothing here can arrive.
    @State private var blocked = false

    var body: some View {
        @Bindable var state = state
        Form {
            if blocked {
                Section {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                } footer: {
                    Text("Notifications are off for Vita in iPhone Settings, so none of these will arrive.")
                }
            }

            Section {
                Toggle("Reminder to log", isOn: Binding(
                    get: { state.uploadReminder.enabled },
                    set: { on in
                        state.uploadReminder.enabled = on
                        if on { Task { await ask() } }
                    }))
                if state.uploadReminder.enabled {
                    Picker("What to log", selection: $state.uploadReminder.kind) {
                        ForEach(LogKind.allCases) { Text($0 == .food ? "Food eaten" : $0.title).tag($0) }
                    }
                    DatePicker("Time", selection: Binding(
                        get: { .todayAt(minutes: state.uploadReminder.minutes) },
                        set: { state.uploadReminder.minutes = $0.minutesSinceMidnight }),
                               displayedComponents: .hourAndMinute)
                    WeekdayPicker(selection: $state.uploadReminder.weekdays)
                }
            } header: {
                Text("Log your data")
            } footer: {
                Text(state.uploadReminder.isDaily ? "Every day. Tap a day to skip it." : "Only on the days picked.")
            }

            Section {
                Toggle("Daily check-in", isOn: Binding(
                    get: { state.notificationsOn },
                    set: { on in
                        if on {
                            Task { await state.enableNotifications(); await refreshStatus() }
                        } else {
                            state.notificationsOn = false
                        }
                    }))
                if state.notificationsOn {
                    DatePicker("Time", selection: Binding(
                        get: { .todayAt(minutes: state.checkInMinutes) },
                        set: { state.checkInMinutes = $0.minutesSinceMidnight }),
                               displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Check-in")
            } footer: {
                Text("A short summary of your day, so you can fix anything that's off.")
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        // Also on coming back from iPhone Settings.
        .task(id: scenePhase) { await refreshStatus() }
    }

    private func ask() async {
        if await NotificationManager.requestAuthorization() { state.refreshNudges() }
        await refreshStatus()
    }

    private func refreshStatus() async {
        blocked = await NotificationManager.authorizationStatus() == .denied
    }
}

/// Seven round day buttons, Monday first. At least one day stays picked.
private struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    /// `Calendar` weekdays, Monday → Sunday.
    private let days = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let names = Calendar.current.standaloneWeekdaySymbols
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    if !on {
                        selection.insert(day)
                    } else if selection.count > 1 {
                        selection.remove(day)
                    }
                } label: {
                    Text(symbols[day - 1])
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(on ? Palette.onInk : Palette.secondary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(on ? Palette.ink : Palette.surface))
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(names[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}
