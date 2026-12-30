import SwiftUI

struct MealBar: View {
    var meals: [Meal]
    var goal: Int

    private struct Block: Identifiable {
        var type: MealType
        var calories: Int
        var id: MealType { type }
    }

    /// One block per kind of meal, in the order they were eaten, so a few snacks don't turn into slivers.
    private var blocks: [Block] {
        meals.reduce(into: []) { out, meal in
            if let i = out.firstIndex(where: { $0.type == meal.type }) {
                out[i].calories += meal.calories
            } else {
                out.append(Block(type: meal.type, calories: meal.calories))
            }
        }
        .filter { $0.calories > 0 }
    }

    private let gap: CGFloat = 2

    var body: some View {
        let blocks = blocks
        let eaten = blocks.reduce(0) { $0 + $1.calories }
        let total = CGFloat(max(goal, eaten, 1))
        VStack(spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: gap) {
                    ForEach(blocks) { block in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Palette.food)
                            .frame(width: width(block, geo.size.width, total))
                    }
                    if eaten < goal { RoundedRectangle(cornerRadius: 4).fill(Palette.stroke) }
                }
            }
            .frame(height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            if !blocks.isEmpty {
                GeometryReader { geo in
                    HStack(spacing: gap) {
                        ForEach(blocks) { block in
                            // A name that doesn't fit under its block is left out; the last one can use the empty part.
                            if block.id == blocks.last?.id {
                                label(block).frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                label(block).frame(width: width(block, geo.size.width, total), alignment: .leading)
                            }
                        }
                    }
                }
                .frame(height: 34)
            }
        }
        .animation(.smooth, value: eaten)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(blocks.map { "\($0.type.title) \($0.calories) calories" }.joined(separator: ", "))
        .accessibilityHidden(blocks.isEmpty)
    }

    private func width(_ block: Block, _ available: CGFloat, _ total: CGFloat) -> CGFloat {
        max(available * CGFloat(block.calories) / total - gap, 2)
    }

    private func label(_ block: Block) -> some View {
        ViewThatFits(in: .horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                Text(block.type.title).foregroundStyle(Palette.secondary)
                Text(block.calories, format: .number).fontWeight(.semibold)
            }
            Text(block.calories, format: .number).fontWeight(.semibold)
            Color.clear.frame(width: 0, height: 0)
        }
        .font(.system(size: 13))
        .lineLimit(1)
    }
}
