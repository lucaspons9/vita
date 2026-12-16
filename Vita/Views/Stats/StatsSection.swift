import SwiftUI

/// The three groups Stats is laid out in, always in this order.
enum StatsSection: String, CaseIterable, Identifiable {
    case rest, movement, nutrition

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rest: "Rest"
        case .movement: "Movement"
        case .nutrition: "Nutrition"
        }
    }

    var subtitle: String {
        switch self {
        case .rest: "How long you sleep, and what it does to your day"
        case .movement: "Walking every day, workouts every week"
        case .nutrition: "Calories against your target, and what you ate"
        }
    }

    var symbol: String {
        switch self {
        case .rest: "moon.fill"
        case .movement: "figure.walk"
        case .nutrition: "fork.knife"
        }
    }

    var color: Color {
        switch self {
        case .rest: Palette.sleep
        case .movement: Palette.steps
        case .nutrition: Palette.food
        }
    }

    var areas: [TrendArea] { TrendArea.allCases.filter { $0.section == self } }
}

/// The label above each group: a tinted icon, a title and one line on what's inside.
struct StatsSectionHeader: View {
    var section: StatsSection

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: section.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(section.color)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(section.color.opacity(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(section.title).font(.system(size: 20, weight: .bold))
                Text(section.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 14)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
