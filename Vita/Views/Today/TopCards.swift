import SwiftUI

/// The dark cards on top of Home, swiped sideways: heart first, then Recovery.
struct TopCards<Heart: View, Second: View>: View {
    @ViewBuilder var heart: Heart
    @ViewBuilder var second: Second
    @State private var page: Int? = 0

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    card(heart).id(0)
                    card(second).id(1)
                }
                .scrollTargetLayout()
                .fixedSize(horizontal: false, vertical: true)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { index in
                    Circle()
                        .fill(index == (page ?? 0) ? Palette.ink : Palette.track)
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
        }
    }

    /// Both cards are as wide as the page and as tall as the taller one.
    private func card(_ content: some View) -> some View {
        content
            .frame(maxHeight: .infinity, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 24).fill(Palette.hero))
            .containerRelativeFrame(.horizontal)
    }
}
