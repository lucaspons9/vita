import SwiftUI
import UserNotifications

/// You → Notifications: your reminders, and ideas for more.
struct NotificationsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    /// Turned off for Vita in iPhone Settings, so nothing here can arrive.
    @State private var blocked = false
    @State private var editing: Reminder?

    private var ideas: [ReminderType] {
        ReminderType.allCases.filter { type in !type.isLog && !state.reminders.contains { $0.type == type } }
    }

    var body: some View {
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
                ForEach(state.reminders) { reminder in
                    row(reminder)
                }
                .onDelete { state.reminders.remove(atOffsets: $0) }
                Button("Add reminder", systemImage: "plus") { editing = .make(.logFood) }
                    .accessibilityIdentifier("add-reminder")
            } header: {
                Text("Your reminders")
            } footer: {
                Text("Tap one to change it, swipe to delete it.")
            }

            if !ideas.isEmpty {
                Section("Ideas") {
                    ForEach(ideas, id: \.self) { type in
                        Button { add(.make(type)) } label: {
                            HStack(spacing: 12) {
                                ReminderIcon(type: type)
                                labels(type.title, detail(.make(type)))
                                Spacer()
                                Image(systemName: "plus.circle.fill").font(.system(size: 22))
                            }
                            .foregroundStyle(Palette.ink)
                        }
                        .accessibilityLabel("Add \(type.title)")
                    }
                }
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { reminder in
            ReminderEditor(reminder: reminder, isNew: !state.reminders.contains { $0.id == reminder.id },
                           onSave: save, onDelete: { id in state.reminders.removeAll { $0.id == id } })
        }
        // Also on coming back from iPhone Settings.
        .task(id: scenePhase) { await refreshStatus() }
    }

    private func row(_ reminder: Reminder) -> some View {
        HStack(spacing: 12) {
            Button { editing = reminder } label: {
                HStack(spacing: 12) {
                    ReminderIcon(type: reminder.type)
                    labels(reminder.type.title, detail(reminder))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Toggle(reminder.type.title, isOn: Binding(
                get: { reminder.enabled },
                set: { on in
                    guard let i = state.reminders.firstIndex(where: { $0.id == reminder.id }) else { return }
                    state.reminders[i].enabled = on
                    if on { Task { await ask() } }
                }))
                .labelsHidden()
        }
    }

    private func labels(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 16, weight: .medium))
            Text(detail).font(.system(size: 12)).foregroundStyle(Palette.secondary)
        }
    }

    /// "10:00 PM · every day · only if no dinner"
    private func detail(_ r: Reminder) -> String {
        if r.type == .windDown { return "30 min before bedtime · \(r.daysText)" }
        var parts = [Date.todayAt(minutes: r.minutes).formatted(date: .omitted, time: .shortened), r.daysText]
        if let condition = r.conditionShort { parts.append(condition) }
        if r.type == .walking { parts.append(state.healthConnected ? "if under half your goal" : "needs Apple Health") }
        return parts.joined(separator: " · ")
    }

    private func save(_ reminder: Reminder) {
        if let i = state.reminders.firstIndex(where: { $0.id == reminder.id }) {
            state.reminders[i] = reminder
            Task { await ask() }
        } else {
            add(reminder)
        }
    }

    private func add(_ reminder: Reminder) {
        state.reminders.append(reminder)
        Task { await ask() }
    }

    private func ask() async {
        if state.reminders.contains(where: \.enabled), await NotificationManager.requestAuthorization() { state.refreshNudges() }
        await refreshStatus()
    }

    private func refreshStatus() async {
        blocked = await NotificationManager.authorizationStatus() == .denied
    }
}

private struct ReminderIcon: View {
    var type: ReminderType

    var body: some View {
        let (symbol, color): (String, Color) = switch type {
        case .logFood: ("fork.knife", Palette.food)
        case .logSleep: ("moon.fill", Palette.sleep)
        case .logWorkout: ("figure.run", Palette.steps)
        case .logWeight: ("scalemass.fill", Palette.fat)
        case .checkIn: ("checkmark", Palette.ink)
        case .weeklyRecap: ("chart.bar.fill", Palette.ink)
        case .walking: ("figure.walk", Palette.steps)
        case .windDown: ("bed.double.fill", Palette.sleep)
        case .noWorkout: ("dumbbell.fill", Palette.steps)
        }
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(color == Palette.ink ? Palette.onInk : .white)
            .frame(width: 32, height: 32)
            .background(Circle().fill(color))
            .accessibilityHidden(true)
    }
}

/// Add or change one reminder, with a preview of what arrives.
private struct ReminderEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var state
    @State var reminder: Reminder
    var isNew: Bool
    var onSave: (Reminder) -> Void
    var onDelete: (UUID) -> Void

    var body: some View {
        NavigationStack {
            Form {
                if reminder.type.isLog {
                    Section("Remind me to log") {
                        Picker("Remind me to log", selection: Binding(get: { reminder.type }, set: change)) {
                            Text("Food").tag(ReminderType.logFood)
                            Text("Sleep").tag(ReminderType.logSleep)
                            Text("Workout").tag(ReminderType.logWorkout)
                            Text("Weight").tag(ReminderType.logWeight)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                }

                Section("When") {
                    if reminder.type == .windDown {
                        LabeledContent("Time", value: "30 min before bedtime")
                    } else {
                        DatePicker("Time", selection: Binding(
                            get: { .todayAt(minutes: reminder.minutes) },
                            set: { reminder.minutes = $0.minutesSinceMidnight }),
                                   displayedComponents: .hourAndMinute)
                    }
                    WeekdayPicker(selection: $reminder.weekdays)
                }

                if reminder.type.isLog {
                    Section {
                        choice("Always", false)
                        choice(reminder.conditionLong, true)
                    } header: {
                        Text("Send it")
                    } footer: {
                        if reminder.onlyIfMissing { Text("Log it first and that reminder is cancelled.") }
                    }
                }

                Section("Preview") {
                    let text = ReminderPlanner.message(reminder, state.reminderContext, today: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text.title).font(.system(size: 15, weight: .semibold))
                        Text(text.body).font(.system(size: 14))
                    }
                }

                if !isNew {
                    Section {
                        Button("Delete reminder", role: .destructive) {
                            onDelete(reminder.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(reminder.type.isLog ? "Reminder" : reminder.type.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(reminder)
                        dismiss()
                    }
                }
            }
        }
    }

    /// Another kind of log: its usual time and days, while this one is still new.
    private func change(to type: ReminderType) {
        if isNew {
            var fresh = Reminder.make(type)
            fresh.id = reminder.id
            fresh.onlyIfMissing = reminder.onlyIfMissing
            reminder = fresh
        } else {
            reminder.type = type
        }
    }

    private func choice(_ title: String, _ value: Bool) -> some View {
        Button { reminder.onlyIfMissing = value } label: {
            HStack {
                Text(title).foregroundStyle(Palette.ink)
                Spacer()
                if reminder.onlyIfMissing == value {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold))
                }
            }
        }
        .accessibilityAddTraits(reminder.onlyIfMissing == value ? .isSelected : [])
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
