import AppIntents
import SwiftUI

/// "7h 30m"
func formatHM(hours: Double) -> String { formatHM(minutes: Int((hours * 60).rounded())) }

func formatHM(minutes: Int) -> String {
    if minutes < 60 { return "\(minutes) min" }
    return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
}

/// Small pill button used on the interactive widgets.
private struct Pill: View {
    var text: String
    var symbol: String? = nil
    var filled = false
    var color: Color = Palette.ink

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
            Text(text).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(filled ? .white : color)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 32)
        .background(Capsule().fill(filled ? color : color.opacity(0.12)))
    }
}

// MARK: Sleep

/// Medium widget: last night, the week's nights, and −30 / +30 / Save.
struct SleepWidgetView: View {
    var snapshot: WidgetSnapshot
    /// What's shown for last night (includes unsaved −/+ changes).
    var hours: Double
    var edited: Bool

    private var status: String {
        if edited { return "Not saved yet" }
        switch snapshot.sleepSource {
        case .saved: return "Saved"
        case .measured: return "From Apple Health"
        case .assumed: return "Your usual schedule"
        }
    }

    private var isSaved: Bool { !edited && snapshot.sleepSource == .saved }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Label("Last night", systemImage: "moon.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.sleep)
                Text(formatHM(hours: hours))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, 2)
                Text(status)
                    .font(.system(size: 11, weight: edited ? .semibold : .regular))
                    .foregroundStyle(edited ? Palette.sleep : Palette.secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                HStack(spacing: 6) {
                    Button(intent: AdjustSleepIntent(minutes: -30)) { Pill(text: "−30", color: Palette.sleep) }
                        .buttonStyle(.plain)
                    Button(intent: AdjustSleepIntent(minutes: 30)) { Pill(text: "+30", color: Palette.sleep) }
                        .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 0) {
                SleepWeekBars(nights: nights, goal: snapshot.sleepGoal)
                Spacer(minLength: 6)
                Button(intent: SaveSleepIntent()) {
                    Pill(text: isSaved ? "Saved" : "Save", symbol: isSaved ? "checkmark" : nil,
                         filled: !isSaved, color: isSaved ? Palette.secondary : Palette.sleep)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Palette.ink)
    }

    private var nights: [Double] {
        var week = snapshot.sleepWeek.isEmpty ? [hours] : snapshot.sleepWeek
        week[week.count - 1] = hours
        return week
    }
}

/// Seven thin bars, last night highlighted, with a dashed goal line.
private struct SleepWeekBars: View {
    var nights: [Double]
    var goal: Double
    private let height: CGFloat = 64
    private let top: Double = 10

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(nights.enumerated()), id: \.offset) { i, h in
                    let last = i == nights.count - 1
                    Capsule()
                        .fill(last ? Palette.sleep : Palette.sleep.opacity(h >= goal - 0.25 ? 0.55 : 0.25))
                        .frame(height: max(CGFloat(min(h, top) / top) * height, 4))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: height, alignment: .bottom)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Palette.secondary.opacity(0.5))
                    .frame(height: 1)
                    .offset(y: -CGFloat(min(goal, top) / top) * height)
            }
            HStack(spacing: 5) {
                ForEach(Array(dayLetters.enumerated()), id: \.offset) { i, letter in
                    Text(letter)
                        .font(.system(size: 9, weight: i == dayLetters.count - 1 ? .bold : .regular))
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// Weekday letter of each morning, ending today.
    private var dayLetters: [String] {
        let cal = Calendar.current
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        return (0..<nights.count).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: .now) ?? .now
            return symbols[cal.component(.weekday, from: day) - 1]
        }
    }
}

// MARK: Activity

/// Medium widget: steps today, workouts this week, and one-tap default activities.
struct ActivityWidgetView: View {
    var snapshot: WidgetSnapshot
    var presets: [ActivityPreset]

    private var lastToday: String? {
        guard let name = snapshot.lastActivity, let at = snapshot.lastActivityAt,
              Calendar.current.isDateInToday(at) else { return nil }
        return "\(name) · \(at.formatted(date: .omitted, time: .shortened))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Walking", systemImage: "figure.walk")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.steps)
                    Text(snapshot.steps.formatted())
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                    Bar(progress: snapshot.stepProgress, color: Palette.steps)
                    Text("of \(snapshot.stepGoal.formatted()) steps")
                        .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Label("This week", systemImage: "dumbbell.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.steps)
                    Text(formatHM(minutes: snapshot.weekWorkoutMinutes))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Bar(progress: snapshot.weekWorkoutGoal > 0
                        ? min(Double(snapshot.weekWorkoutMinutes) / Double(snapshot.weekWorkoutGoal), 1) : 0,
                        color: Palette.steps)
                    Text(lastToday.map { "✓ \($0)" } ?? "of \(formatHM(minutes: snapshot.weekWorkoutGoal)) goal")
                        .font(.system(size: 11, weight: lastToday == nil ? .regular : .semibold))
                        .foregroundStyle(lastToday == nil ? Palette.secondary : Palette.steps)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            if presets.isEmpty {
                Text("Add your usual activities in Vita → You to log them from here.")
                    .font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    .lineLimit(2)
            } else {
                HStack(spacing: 8) {
                    ForEach(presets.prefix(2)) { preset in
                        Button(intent: LogActivityIntent(presetID: preset.id.uuidString)) {
                            Pill(text: preset.title, symbol: preset.kind.symbol, color: Palette.steps)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .foregroundStyle(Palette.ink)
    }
}

private struct Bar: View {
    var progress: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.15))
                Capsule().fill(color).frame(width: max(geo.size.width * min(max(progress, 0), 1), 6))
            }
        }
        .frame(height: 6)
        .padding(.vertical, 3)
    }
}
