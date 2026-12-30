import SwiftUI

/// The shared frame of a card's detail: pushed in a navigation stack, cards on Home's background.
struct DetailScreen<Content: View>: View {
    var title: String
    var day: Date
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !Calendar.current.isDateInToday(day) {
                    Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                }
                content
            }
            .padding(16)
        }
        .background(Palette.homeBackground)
        .foregroundStyle(Palette.ink)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct DetailCard<Content: View>: View {
    var title: String = ""
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.homeCard))
    }
}
