import SwiftUI

extension VitaScore.Part {
    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .activity: "Activity"
        case .food: "Food"
        }
    }
    var symbol: String {
        switch self {
        case .sleep: "moon.fill"
        case .activity: "figure.walk"
        case .food: "flame.fill"
        }
    }
    var color: Color {
        switch self {
        case .sleep: Palette.sleep
        case .activity: Palette.steps
        case .food: Palette.food
        }
    }
}

extension VitaScore {
    var hint: String {
        if let weakest { return "\(weakest.title) is holding you back" }
        guard total > 0 else { return "Log a meal to get started." }
        // Only call it balanced when all three parts have data.
        return missingParts.isEmpty ? "Balanced day. Keep it up." : "Log \(missingList) for a full score"
    }

    /// "sleep and food"
    var missingList: String {
        let names = missingParts.map { $0.title.lowercased() }
        return names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names.joined()
    }
}

struct ScoreDial: View {
    var score: Int
    var lineWidth: CGFloat = 10
    var fontSize: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(Double(score) / 100, 1)))
                .stroke(AngularGradient(colors: [Palette.sleep, Palette.steps, Palette.food, Palette.sleep], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(score)")
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText())
        }
    }
}

struct PartBar: View {
    var part: VitaScore.Part
    var value: Int?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: part.symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(part.color)
                .frame(width: 14)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(part.color.opacity(0.15))
                    Capsule().fill(part.color).frame(width: geo.size.width * Double(value ?? 0) / 100)
                }
            }
            .frame(height: 6)
            Text(value.map(String.init) ?? "–")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .frame(width: 24, alignment: .trailing)
        }
    }
}

struct DeltaBadge: View {
    var delta: Int
    var label = "vs week"

    var body: some View {
        let color = delta >= 0 ? Palette.steps : Palette.secondary
        Text("\(delta >= 0 ? "+" : "")\(delta) \(label)")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}
