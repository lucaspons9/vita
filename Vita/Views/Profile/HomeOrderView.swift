import SwiftUI

/// The sections under Home's top cards, in the order you want them.
enum HomeCard: String, CaseIterable, Identifiable {
    case sleep, food, activity

    static let key = "homeOrder"

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .sleep: "moon.fill"
        case .food: "fork.knife"
        case .activity: "figure.walk"
        }
    }

    /// The saved order; anything missing from it goes last.
    static func order(_ saved: String) -> [HomeCard] {
        let chosen = saved.split(separator: ",").compactMap { HomeCard(rawValue: String($0)) }
        return chosen + allCases.filter { !chosen.contains($0) }
    }
}

struct HomeOrderView: View {
    @AppStorage(HomeCard.key, store: AppGroup.defaults) private var saved = ""

    var body: some View {
        List {
            Section {
                ForEach(HomeCard.order(saved)) { card in
                    Label(card.title, systemImage: card.symbol)
                }
                .onMove { from, to in
                    var cards = HomeCard.order(saved)
                    cards.move(fromOffsets: from, toOffset: to)
                    saved = cards.map(\.rawValue).joined(separator: ",")
                }
            } footer: {
                Text("Drag to reorder. The heart and Recovery cards stay on top.")
            }
        }
        // Always draggable: reordering is all this screen does.
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Home order")
    }
}
