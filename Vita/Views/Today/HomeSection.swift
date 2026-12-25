import SwiftUI

/// A section of Home: its name and a short note over a white card. Each one draws its own data its own way.
struct HomeSection<Content: View>: View {
    var title: String
    var note: String = ""
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(note)
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, 2)
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 20).fill(Palette.surface))
        }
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

/// A button in a section's action row: a quiet fill, or solid colour when done.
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
            .background(RoundedRectangle(cornerRadius: 12).fill(filled ? color : Palette.canvas))
        }
        .buttonStyle(PressableStyle())
    }
}
