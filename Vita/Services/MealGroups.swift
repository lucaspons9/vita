import Foundation

/// Groups meals that are the same food written differently ("Chicken, rice and salad" / "chicken with rice & salad"),
/// by how many words their standard names share.
enum MealGroups {
    struct Group: Equatable {
        /// The title it was logged under most often.
        var name: String
        var meals: [Meal]
    }

    /// Two meals are the same food when their words are at least this similar (Dice coefficient).
    static let threshold = 0.8

    /// Connecting words in English and Spanish that say nothing about the food.
    private static let fillers: Set<String> = [
        "and", "with", "the", "a", "an", "of", "in", "on", "some",
        "y", "e", "con", "de", "del", "la", "el", "los", "las", "en", "al", "un", "una",
    ]

    /// Lowercased, accent-free food words, without fillers and with a plain English plural folded.
    static func words(_ text: String) -> Set<String> {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let tokens = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(tokens.compactMap { word -> String? in
            guard !fillers.contains(word) else { return nil }
            return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
        })
    }

    /// Dice coefficient: twice the shared words over all words. 1 means the same words.
    static func similarity(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty || !b.isEmpty else { return 1 }
        return 2 * Double(a.intersection(b).count) / Double(a.count + b.count)
    }

    /// The text a meal is matched on: its standard name, or its title on meals from before there was one.
    static func key(_ meal: Meal) -> String {
        let standard = meal.standard?.trimmingCharacters(in: .whitespaces) ?? ""
        return standard.isEmpty ? meal.title : standard
    }

    /// Meals in order; each joins the first group whose first meal it matches, else starts a new one.
    /// Comparing with a group's first meal (not any meal in it) keeps a group from drifting into another food.
    /// Most eaten first.
    static func group(_ meals: [Meal], threshold: Double = threshold) -> [Group] {
        var seeds: [Set<String>] = []
        var members: [[Meal]] = []
        for meal in meals.sorted(by: { $0.date < $1.date }) {
            let w = words(key(meal))
            guard !w.isEmpty else { continue }
            if let i = seeds.firstIndex(where: { similarity($0, w) >= threshold }) {
                members[i].append(meal)
            } else {
                seeds.append(w)
                members.append([meal])
            }
        }
        return members.map { meals in
            let titles = Dictionary(grouping: meals, by: \.title)
            let name = titles.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key ?? meals[0].title
            return Group(name: name, meals: meals)
        }
        .sorted { $0.meals.count > $1.meals.count }
    }
}
