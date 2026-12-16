import SwiftUI

/// "What you ate": the dishes you had most in the current week or month.
struct TopDishesCard: View {
    @Environment(AppState.self) private var state
    var interval: DateInterval?
    var unit: Insights.PeriodUnit

    private struct Row: Identifiable {
        var id: String
        var name: String
        var symbol: String
        var count: Int
        var calories: Int
    }

    var body: some View {
        let meals = interval.map { i in state.meals.filter { i.contains($0.date) } } ?? []
        let rows = Self.rows(meals, dishes: state.dishes)
        let top = Array(rows.prefix(5))
        let most = top.first?.count ?? 1

        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("What you ate").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text("\(meals.count) \(meals.count == 1 ? "meal" : "meals") \(unit == .week ? "this week" : "this month")")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                }

                if top.isEmpty {
                    Text("Nothing logged \(unit == .week ? "this week" : "this month") yet")
                        .font(.system(size: 14)).foregroundStyle(Palette.secondary)
                } else {
                    VStack(spacing: 12) {
                        ForEach(top) { row in
                            HStack(spacing: 12) {
                                Image(systemName: row.symbol)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Palette.food)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(Palette.food.opacity(0.12)))
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(row.name).font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
                                        Spacer(minLength: 8)
                                        Text("\(row.calories.formatted()) kcal")
                                            .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                                    }
                                    GeometryReader { geo in
                                        Capsule().fill(Palette.track)
                                            .overlay(alignment: .leading) {
                                                Capsule().fill(Palette.food)
                                                    .frame(width: max(geo.size.width * Double(row.count) / Double(most), 6))
                                            }
                                    }
                                    .frame(height: 5)
                                }
                                Text("×\(row.count)")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .frame(width: 32, alignment: .trailing)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(row.name), \(row.count) times, \(row.calories) calories each")
                        }
                    }
                    if rows.count > top.count {
                        Text("+ \(rows.count - top.count) more")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.secondary)
                    }
                }
            }
            .foregroundStyle(Palette.ink)
        }
    }

    /// Meals grouped by dish (or by name when not logged from a dish), most eaten first.
    private static func rows(_ meals: [Meal], dishes: [Dish]) -> [Row] {
        let byID = Dictionary(dishes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let groups = Dictionary(grouping: meals) { meal in
            meal.dishID?.uuidString ?? meal.title.trimmingCharacters(in: .whitespaces).lowercased()
        }
        return groups.compactMap { key, meals -> Row? in
            guard let first = meals.first else { return nil }
            let name = first.dishID.flatMap { byID[$0]?.name } ?? first.title
            guard !name.isEmpty else { return nil }
            let calories = meals.reduce(0) { $0 + $1.calories } / meals.count
            let type = Dictionary(grouping: meals, by: \.type).max { $0.value.count < $1.value.count }?.key ?? first.type
            return Row(id: key, name: name, symbol: type.symbol, count: meals.count, calories: calories)
        }
        .sorted { ($0.count, $0.calories) > ($1.count, $1.calories) }
    }
}
