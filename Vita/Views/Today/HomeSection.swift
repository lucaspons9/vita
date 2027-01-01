import SwiftUI
import UniformTypeIdentifiers

/// Home's cards under the hero. Hold one and drag it; the order is saved.
enum HomeCardKind: String, CaseIterable, Identifiable {
    case body, sleep, activity, food

    static let key = "homeOrder"

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    /// The saved order. A card it doesn't mention (Body is newer than it) goes where it is by default.
    static func order(_ saved: String) -> [HomeCardKind] {
        var cards: [HomeCardKind] = []
        for name in saved.split(separator: ",") {
            if let card = HomeCardKind(rawValue: String(name)), !cards.contains(card) { cards.append(card) }
        }
        for (index, card) in allCases.enumerated() where !cards.contains(card) {
            cards.insert(card, at: min(index, cards.count))
        }
        return cards
    }

    /// The order with `dragged` taking the place of `target`.
    static func moving(_ dragged: HomeCardKind, to target: HomeCardKind, in saved: String) -> String {
        var cards = order(saved)
        guard dragged != target, let from = cards.firstIndex(of: dragged), let to = cards.firstIndex(of: target) else { return saved }
        cards.remove(at: from)
        cards.insert(dragged, at: to)
        return cards.map(\.rawValue).joined(separator: ",")
    }
}

/// Makes room for the dragged card as it passes over another.
struct HomeCardDrop: DropDelegate {
    let card: HomeCardKind
    @Binding var dragging: HomeCardKind?
    @Binding var order: String

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != card else { return }
        withAnimation(.snappy) { order = HomeCardKind.moving(dragging, to: card, in: order) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// A card of Home: its name, an arrow to its detail, and its content.
struct HomeCardView<Detail: View, Content: View>: View {
    var title: String
    var note: String = ""
    @ViewBuilder var detail: Detail
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The whole header opens the detail, title included.
            NavigationLink {
                detail
            } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 4)
                    Text(note)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.secondary)
                }
                .lineLimit(1)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(note.isEmpty ? "\(title) details" : "\(title) details, \(note)")
            .accessibilityIdentifier("detail-\(title.lowercased())")
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.homeCard))
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 22))
    }
}

/// "6h 18m of 8h".
struct HomeValue: View {
    var value: String
    var goal: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value)
                .font(.system(size: 30, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(goal)
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .animation(.smooth, value: value)
        .accessibilityElement(children: .combine)
    }
}

/// A button in a card's action row: a quiet fill, or solid colour when done.
struct CardButton: View {
    var text: String
    var symbol: String?
    var color: Color
    var filled = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(filled ? .white : color)
                }
                Text(text)
            }
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .foregroundStyle(filled ? .white : Palette.ink)
            .background(RoundedRectangle(cornerRadius: 12).fill(filled ? color : Palette.homeBackground))
        }
        .buttonStyle(PressableStyle())
    }
}

/// The small round "+" at the bottom right of a card.
struct PlusIcon: View {
    var color: Color

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(Circle().fill(color))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// A named bar filling towards a goal.
struct GoalBar: View {
    var name: String
    var value: Int
    var goal: Int
    var unit: String
    var color: Color
    var height: CGFloat = 8

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(name).foregroundStyle(Palette.secondary)
                Spacer()
                Text("\(value.formatted()) / \(goal.formatted()) \(unit)")
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .font(.system(size: 14))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.18))
                    Capsule().fill(color)
                        .frame(width: geo.size.width * min(Double(value) / Double(max(goal, 1)), 1))
                }
            }
            .frame(height: height)
        }
        .animation(.smooth, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) \(value) of \(goal) \(unit)")
    }
}

/// How the food goal you follow is counted and drawn.
extension FoodFocus {
    var unit: String { self == .calories ? "kcal" : "g" }
    /// The unit where there's no title to say what it counts.
    var longUnit: String { self == .calories ? "kcal" : "g protein" }
    var color: Color { self == .calories ? Palette.food : Palette.protein }
    var other: FoodFocus { self == .calories ? .protein : .calories }

    func value(of meals: [Meal]) -> Int {
        meals.reduce(0) { $0 + (self == .calories ? $1.calories : $1.protein) }
    }

    func value(of analyses: [FoodAnalysis]) -> Int {
        analyses.flatMap(\.items).reduce(0) { $0 + (self == .calories ? $1.calories : $1.protein) }
    }

    func goal(in plan: Plan) -> Int { self == .calories ? plan.calories : plan.protein }
}
