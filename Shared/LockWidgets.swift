import AppIntents
import SwiftUI
import WidgetKit

/// The food goal you follow against today, the week's average, and a mic. A tap anywhere opens Vita recording.
struct LockFoodView: View {
    var snapshot: WidgetSnapshot
    var now: Date = .now

    var body: some View {
        let isToday = Calendar.current.isDate(snapshot.updatedAt, inSameDayAs: now)
        let protein = snapshot.food?.followsProtein ?? false
        let value = !isToday ? 0 : protein ? snapshot.food?.protein ?? 0 : snapshot.calories
        let goal = protein ? snapshot.food?.proteinGoal ?? 0 : snapshot.calorieGoal
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value.formatted()).font(.system(size: 21, weight: .bold, design: .rounded))
                    Text("/ \(goal.formatted()) \(protein ? "g protein" : "kcal")").font(.system(size: 11, weight: .semibold))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                ProgressView(value: min(Double(value) / Double(max(goal, 1)), 1))
                    .progressViewStyle(.linear)
                    .tint(.primary)
                Text(snapshot.food?.weekAverage.map { "Week avg \($0.formatted())\(protein ? " g" : "")" } ?? "No week average yet")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            LockButtonFace(symbol: "mic.fill")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) of \(goal) \(protein ? "grams of protein" : "calories"). Dictate what you ate")
    }
}

/// Last night from the band, and a button that reads the band without opening Vita.
struct LockSleepView: View {
    var snapshot: WidgetSnapshot
    var syncing: Bool
    var failed: Bool
    var now: Date = .now

    var body: some View {
        let night = snapshot.night.flatMap { Calendar.current.isDate($0.day, inSameDayAs: now) ? $0 : nil }
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(night.map { formatHM(hours: $0.hours) } ?? "–").font(.system(size: 21, weight: .bold, design: .rounded))
                    Text(night?.score.map { "· \($0)" } ?? (night == nil ? "last night" : ""))
                        .font(.system(size: 11, weight: .semibold))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                stages(night?.stretches ?? [])
                Text(status(night))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Button(intent: SyncBandIntent()) {
                LockButtonFace(symbol: syncing ? "ellipsis" : "arrow.triangle.2.circlepath")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sync band")
        }
    }

    private func status(_ night: WidgetSnapshot.Night?) -> String {
        if syncing { return "Syncing band…" }
        if failed { return "Couldn't reach band" }
        guard let night else { return "Tap to sync" }
        return night.weekAverageHours.map { "Week avg \(formatHM(hours: $0))" } ?? "Synced"
    }

    /// The night left to right, deeper sleep brighter.
    private func stages(_ stretches: [WidgetSnapshot.Night.Stretch]) -> some View {
        GeometryReader { geo in
            let total = max(stretches.reduce(0) { $0 + $1.minutes }, 1)
            let width = max(geo.size.width - CGFloat(max(stretches.count - 1, 0)), 0)
            HStack(spacing: 1) {
                if stretches.isEmpty {
                    Capsule().fill(Color.primary.opacity(0.25))
                } else {
                    ForEach(Array(stretches.enumerated()), id: \.offset) { _, stretch in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity([0.25, 0.55, 0.75, 1][min(max(stretch.stage, 0), 3)]))
                            .frame(width: width * stretch.minutes / total)
                    }
                }
            }
        }
        .frame(height: 7)
    }
}

/// A filled circle with the symbol cut out, so it reads on the one-colour lock screen.
private struct LockButtonFace: View {
    var symbol: String

    var body: some View {
        ZStack {
            Circle().fill(.primary)
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold))
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: 42, height: 42)
    }
}
