import Foundation

struct FoodAnalysis: Equatable, Identifiable {
    var id = UUID()
    var title: String
    var items: [FoodItem]
    var healthScore: Int
    /// Meal the user named ("for lunch…"), if any.
    var type: MealType? = nil
    /// What the user said they ate for this meal, in their words.
    var dish = ""
}

struct FoodResult {
    enum Source { case ownKey, vita, offline }
    /// One entry per meal described (e.g. lunch and dinner in one go).
    var meals: [FoodAnalysis]
    var source: Source
    /// Free hosted logs left after this one (nil for Pro or when unknown).
    var freeRemaining: Int?
    var isPro = false
    /// The hosted free allowance is used up; `meals` is the offline estimate.
    var limitReached = false
}

enum FoodAnalyzer {
    static let model = "gpt-4o-mini"

    /// Own OpenAI key first, then Vita's hosted AI (free allowance or Pro), else the on-device estimator.
    static func analyze(_ text: String, apiKey: String, transaction: String?) async -> FoodResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !apiKey.isEmpty {
            if let meals = try? await openAI(trimmed, apiKey: apiKey), !meals.isEmpty {
                return FoodResult(meals: meals, source: .ownKey)
            }
        } else if let hosted = await VitaAPI.analyze(trimmed, transaction: transaction) {
            switch hosted {
            case .ok(let meals, let remaining, let pro) where !meals.isEmpty:
                return FoodResult(meals: meals, source: .vita, freeRemaining: remaining, isPro: pro)
            case .limitReached(let pro):
                return FoodResult(meals: LocalFoodEstimator.estimateMeals(trimmed), source: .offline,
                                  freeRemaining: pro ? nil : 0, isPro: pro, limitReached: !pro)
            default:
                break
            }
        }
        return FoodResult(meals: LocalFoodEstimator.estimateMeals(trimmed), source: .offline)
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        let choices: [Choice]
    }

    struct Payload: Decodable {
        struct Item: Decodable {
            let name: String
            let calories: Double
            let protein: Double
            let carbs: Double
            let fat: Double
        }
        let title: String
        let health_score: Int
        let items: [Item]
        var type: String?
        var dish: String?
    }

    struct MultiPayload: Decodable {
        let meals: [Payload]
    }

    private static func openAI(_ text: String, apiKey: String) async throws -> [FoodAnalysis] {
        var req = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let system = """
        You are a nutrition assistant. The user describes what they ate, in any language, possibly several meals \
        at once (e.g. lunch and dinner). Split it into one entry per meal and estimate realistic portions. \
        Return ONLY JSON: {"meals": [{"type": "breakfast"|"lunch"|"dinner"|"snack"|null (null if no meal was named), \
        "dish": what they said they ate for that meal, in their words and language, tidied up, \
        "title": short meal name in the user's language, "health_score": integer 1-10, \
        "items": [{"name": string, "calories": number, "protein": grams, "carbs": grams, "fat": grams}]}]}.
        """
        let body: [String: Any] = [
            "model": model,
            "response_format": ["type": "json_object"],
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": text],
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let chat = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = chat.choices.first?.message.content.data(using: .utf8) else { throw URLError(.cannotParseResponse) }
        return try JSONDecoder().decode(MultiPayload.self, from: content).meals.map(make).filter { !$0.items.isEmpty }
    }

    static func make(_ p: Payload) -> FoodAnalysis {
        FoodAnalysis(
            title: p.title,
            items: p.items.map {
                FoodItem(name: $0.name, calories: Int($0.calories.rounded()), protein: Int($0.protein.rounded()),
                         carbs: Int($0.carbs.rounded()), fat: Int($0.fat.rounded()))
            },
            healthScore: min(max(p.health_score, 1), 10),
            type: p.type.flatMap(MealType.init(rawValue:)),
            dish: p.dish ?? ""
        )
    }
}

// MARK: Many dishes at once

struct DishesResult {
    var dishes: [Dish]
    var source: FoodResult.Source
    var freeRemaining: Int?
    var isPro = false
    var limitReached = false
}

extension FoodAnalyzer {
    /// "For breakfast oatmeal or toast with egg, lunch is chicken and rice…" → one estimated dish each.
    /// Same order as `analyze`: own key, then Vita's hosted AI (one log for the whole list), else on-device.
    static func analyzeDishes(_ text: String, apiKey: String, transaction: String?, offline: Bool = false) async -> DishesResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if offline { return DishesResult(dishes: LocalFoodEstimator.estimateDishes(trimmed), source: .offline) }
        if !apiKey.isEmpty {
            if let dishes = try? await openAIDishes(trimmed, apiKey: apiKey), !dishes.isEmpty {
                return DishesResult(dishes: dishes, source: .ownKey)
            }
        } else if let hosted = await VitaAPI.analyzeDishes(trimmed, transaction: transaction) {
            switch hosted {
            case .ok(let dishes, let remaining, let pro) where !dishes.isEmpty:
                return DishesResult(dishes: dishes, source: .vita, freeRemaining: remaining, isPro: pro)
            case .limitReached(let pro):
                return DishesResult(dishes: LocalFoodEstimator.estimateDishes(trimmed), source: .offline,
                                    freeRemaining: pro ? nil : 0, isPro: pro, limitReached: !pro)
            default:
                break
            }
        }
        return DishesResult(dishes: LocalFoodEstimator.estimateDishes(trimmed), source: .offline)
    }

    static let dishesPrompt = """
    You are a nutrition assistant helping someone list the dishes they eat often, so they can log them later in one tap. \
    They describe their usual dishes, in any language, often grouped by meal ("for breakfast I have oatmeal or toast with egg; \
    lunch is usually chicken and rice"). Split the text into separate dishes: each alternative ("or", "sometimes", a new \
    sentence) is its own dish, while things eaten together ("toast with egg and coffee") are one dish. Do not invent dishes. \
    Estimate one typical portion of each. Return ONLY JSON: \
    {"dishes": [{"name": dish name in the user's language, at most 40 characters, \
    "short_name": at most 18 characters, for a small widget button, \
    "meals": array of one or more of "breakfast","lunch","dinner","snack" (the meals the user said; \
    if none was said, the most likely one; several if they said so, e.g. "for lunch or dinner"), \
    "health_score": integer 1-10, "calories": number, "protein": grams, "carbs": grams, "fat": grams}]}.
    """

    struct DishPayload: Decodable {
        let name: String
        var short_name: String?
        var meals: [String]?
        var health_score: Double?
        let calories: Double
        var protein: Double?
        var carbs: Double?
        var fat: Double?
    }

    struct DishesPayload: Decodable { let dishes: [DishPayload] }

    static func makeDish(_ p: DishPayload) -> Dish? {
        let name = String(p.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Dish.nameLimit))
        guard !name.isEmpty, p.calories > 0 else { return nil }
        let short = p.short_name.map { String($0.trimmingCharacters(in: .whitespaces).prefix(Dish.shortNameLimit)) }
        var dish = Dish(name: name, shortName: short?.isEmpty == false && short != name ? short : nil, meal: .lunch,
                        calories: Int(p.calories.rounded()), protein: Int((p.protein ?? 0).rounded()),
                        carbs: Int((p.carbs ?? 0).rounded()), fat: Int((p.fat ?? 0).rounded()),
                        healthScore: min(max(Int((p.health_score ?? 6).rounded()), 1), 10))
        let meals = (p.meals ?? []).compactMap(MealType.init(rawValue:))
        if !meals.isEmpty { dish.meals = meals }
        return dish
    }

    private static func openAIDishes(_ text: String, apiKey: String) async throws -> [Dish] {
        var req = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "response_format": ["type": "json_object"],
            "temperature": 0.2,
            "max_tokens": 3000, // ~25 dishes; keeps a long ramble cheap
            "messages": [
                ["role": "system", "content": dishesPrompt],
                ["role": "user", "content": text],
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        struct Chat: Decodable {
            struct Choice: Decodable { struct Message: Decodable { let content: String }; let message: Message }
            let choices: [Choice]
        }
        let chat = try JSONDecoder().decode(Chat.self, from: data)
        guard let content = chat.choices.first?.message.content.data(using: .utf8) else { throw URLError(.cannotParseResponse) }
        return try JSONDecoder().decode(DishesPayload.self, from: content).dishes.compactMap(makeDish).prefix(25).map { $0 }
    }
}

/// Offline fallback: keyword matching against common foods with typical portions.
enum LocalFoodEstimator {
    private struct Food {
        let name: String
        let keys: [String]
        let kcal: Int, p: Int, c: Int, f: Int
        let score: Int
    }

    private static let foods: [Food] = [
        Food(name: "Egg", keys: ["egg", "eggs", "huevo", "huevos"], kcal: 78, p: 6, c: 1, f: 5, score: 8),
        Food(name: "Toast", keys: ["toast", "bread", "slice of bread", "pan", "tostada"], kcal: 80, p: 3, c: 14, f: 1, score: 6),
        Food(name: "Avocado toast", keys: ["avocado toast"], kcal: 250, p: 6, c: 24, f: 15, score: 8),
        Food(name: "Avocado", keys: ["avocado", "aguacate"], kcal: 160, p: 2, c: 9, f: 15, score: 9),
        Food(name: "Oatmeal", keys: ["oatmeal", "oats", "porridge", "avena"], kcal: 160, p: 6, c: 27, f: 3, score: 9),
        Food(name: "Greek yogurt", keys: ["greek yogurt", "yogurt", "yoghurt", "yogur"], kcal: 130, p: 15, c: 8, f: 4, score: 9),
        Food(name: "Granola", keys: ["granola", "cereal", "cereales"], kcal: 200, p: 5, c: 32, f: 7, score: 5),
        Food(name: "Banana", keys: ["banana", "platano", "plátano"], kcal: 105, p: 1, c: 27, f: 0, score: 8),
        Food(name: "Apple", keys: ["apple", "manzana"], kcal: 95, p: 0, c: 25, f: 0, score: 9),
        Food(name: "Berries", keys: ["berries", "strawberries", "blueberries", "fresas"], kcal: 60, p: 1, c: 14, f: 0, score: 10),
        Food(name: "Orange juice", keys: ["orange juice", "juice", "zumo"], kcal: 110, p: 2, c: 26, f: 0, score: 5),
        Food(name: "Coffee with milk", keys: ["latte", "cappuccino", "coffee with milk", "cafe con leche", "café con leche"], kcal: 120, p: 6, c: 10, f: 5, score: 6),
        Food(name: "Coffee", keys: ["coffee", "espresso", "cafe", "café"], kcal: 5, p: 0, c: 0, f: 0, score: 7),
        Food(name: "Milk", keys: ["milk", "leche"], kcal: 120, p: 8, c: 12, f: 5, score: 7),
        Food(name: "Croissant", keys: ["croissant", "cruasan"], kcal: 230, p: 5, c: 26, f: 12, score: 3),
        Food(name: "Pancakes", keys: ["pancake", "pancakes", "tortitas"], kcal: 350, p: 8, c: 50, f: 12, score: 4),
        Food(name: "Chicken breast", keys: ["chicken", "pollo"], kcal: 250, p: 45, c: 0, f: 6, score: 9),
        Food(name: "Salmon", keys: ["salmon", "salmón"], kcal: 360, p: 34, c: 0, f: 23, score: 9),
        Food(name: "Tuna", keys: ["tuna", "atun", "atún"], kcal: 180, p: 30, c: 0, f: 6, score: 9),
        Food(name: "Steak", keys: ["steak", "beef", "ternera", "filete"], kcal: 420, p: 40, c: 0, f: 28, score: 6),
        Food(name: "Burger", keys: ["burger", "hamburger", "hamburguesa"], kcal: 550, p: 28, c: 40, f: 30, score: 3),
        Food(name: "Pizza slice", keys: ["pizza"], kcal: 285, p: 12, c: 36, f: 10, score: 3),
        Food(name: "Pasta", keys: ["pasta", "spaghetti", "macarrones", "espaguetis"], kcal: 400, p: 14, c: 75, f: 5, score: 5),
        Food(name: "Rice", keys: ["rice", "arroz"], kcal: 240, p: 5, c: 53, f: 1, score: 6),
        Food(name: "Paella", keys: ["paella"], kcal: 550, p: 25, c: 70, f: 18, score: 6),
        Food(name: "Spanish omelette", keys: ["tortilla de patatas", "spanish omelette", "tortilla"], kcal: 300, p: 10, c: 20, f: 20, score: 5),
        Food(name: "Salad", keys: ["salad", "ensalada"], kcal: 150, p: 4, c: 12, f: 10, score: 10),
        Food(name: "Vegetables", keys: ["vegetables", "veggies", "broccoli", "verduras", "brocoli"], kcal: 80, p: 4, c: 14, f: 1, score: 10),
        Food(name: "Potatoes", keys: ["potato", "potatoes", "patatas"], kcal: 160, p: 4, c: 36, f: 0, score: 6),
        Food(name: "Fries", keys: ["fries", "chips", "patatas fritas"], kcal: 365, p: 4, c: 48, f: 17, score: 2),
        Food(name: "Sandwich", keys: ["sandwich", "bocadillo", "bocata"], kcal: 450, p: 22, c: 45, f: 18, score: 5),
        Food(name: "Wrap", keys: ["wrap", "burrito"], kcal: 500, p: 25, c: 55, f: 18, score: 5),
        Food(name: "Sushi", keys: ["sushi"], kcal: 350, p: 15, c: 60, f: 5, score: 7),
        Food(name: "Soup", keys: ["soup", "sopa", "crema"], kcal: 180, p: 8, c: 20, f: 6, score: 8),
        Food(name: "Lentils", keys: ["lentils", "lentejas", "beans", "chickpeas", "garbanzos"], kcal: 230, p: 18, c: 40, f: 1, score: 10),
        Food(name: "Cheese", keys: ["cheese", "queso"], kcal: 110, p: 7, c: 1, f: 9, score: 5),
        Food(name: "Ham", keys: ["ham", "jamon", "jamón"], kcal: 70, p: 10, c: 1, f: 3, score: 5),
        Food(name: "Nuts", keys: ["nuts", "almonds", "walnuts", "frutos secos", "almendras"], kcal: 170, p: 6, c: 6, f: 15, score: 8),
        Food(name: "Protein shake", keys: ["protein shake", "shake", "batido"], kcal: 160, p: 25, c: 8, f: 3, score: 7),
        Food(name: "Chocolate", keys: ["chocolate"], kcal: 210, p: 3, c: 24, f: 13, score: 3),
        Food(name: "Cookie", keys: ["cookie", "cookies", "galleta", "galletas"], kcal: 150, p: 2, c: 20, f: 7, score: 2),
        Food(name: "Ice cream", keys: ["ice cream", "helado"], kcal: 270, p: 5, c: 31, f: 14, score: 2),
        Food(name: "Soda", keys: ["soda", "coke", "cola", "refresco"], kcal: 140, p: 0, c: 39, f: 0, score: 1),
        Food(name: "Beer", keys: ["beer", "cerveza", "caña"], kcal: 150, p: 1, c: 13, f: 0, score: 2),
        Food(name: "Wine", keys: ["wine", "vino"], kcal: 125, p: 0, c: 4, f: 0, score: 3),
    ]

    private static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "half": 0.5, "couple": 2,
        "un": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "medio": 0.5, "media": 0.5,
    ]

    private static let mealWords: [(MealType, [String])] = [
        (.breakfast, ["breakfast", "desayuno", "desayuné", "desayune"]),
        (.lunch, ["lunch", "almuerzo", "comida"]),
        (.dinner, ["dinner", "supper", "cena", "cené", "cene"]),
        (.snack, ["snack", "snacks", "merienda", "merendé", "merende"]),
    ]

    /// Splits "pasta for lunch and salad for dinner" (or "lunch: pasta, dinner: salad") into one estimate per meal.
    static func estimateMeals(_ text: String) -> [FoodAnalysis] {
        let lower = text.lowercased() as NSString
        var marks: [(type: MealType, range: NSRange)] = []
        for (type, words) in mealWords {
            for w in words {
                let re = try! NSRegularExpression(pattern: "\\b\(w)\\b")
                for m in re.matches(in: lower as String, range: NSRange(location: 0, length: lower.length)) {
                    marks.append((type, m.range))
                }
            }
        }
        marks.sort { $0.range.location < $1.range.location }
        guard Set(marks.map(\.type)).count > 1 else {
            var single = estimate(text)
            single.type = marks.first?.type
            single.dish = tidy(text)
            return [single]
        }

        func slice(_ from: Int, _ to: Int) -> String { lower.substring(with: NSRange(location: from, length: max(to - from, 0))) }
        let head = slice(0, marks[0].range.location)
        let tail = slice(NSMaxRange(marks[marks.count - 1].range), lower.length)
        // "pasta for lunch, salad for dinner": the food comes before each meal word.
        let foodFirst = !matches(head).items.isEmpty && matches(tail).items.isEmpty

        var textByType: [(MealType, String)] = []
        for (i, mark) in marks.enumerated() {
            let part = foodFirst
                ? slice(i == 0 ? 0 : NSMaxRange(marks[i - 1].range), mark.range.location)
                : slice(NSMaxRange(mark.range), i + 1 < marks.count ? marks[i + 1].range.location : lower.length)
            if let j = textByType.firstIndex(where: { $0.0 == mark.type }) {
                textByType[j].1 += ", " + part
            } else {
                textByType.append((mark.type, part))
            }
        }
        let meals = textByType.compactMap { type, part -> FoodAnalysis? in
            let found = matches(part)
            guard !found.items.isEmpty else { return nil }
            var a = analysis(found.items, found.scores)
            a.type = type
            a.dish = tidy(part)
            return a
        }
        if meals.isEmpty {
            var single = estimate(text)
            single.dish = tidy(text)
            return [single]
        }
        return meals
    }

    /// Offline split of a list of usual dishes: sentences and "or" separate dishes, a meal word applies
    /// until the next one. Only parts with a known food become dishes.
    static func estimateDishes(_ text: String) -> [Dish] {
        let lower = text.lowercased()
        var parts = [lower]
        for sep in [".", ";", "\n", "!", "?", " or ", " o ", " u ", " sometimes ", " a veces "] {
            parts = parts.flatMap { $0.components(separatedBy: sep) }
        }
        let filler = ["usually", "normally", "often", "sometimes", "i have", "i eat", "i like", "i had", "it's", "is", "are",
                      "my", "for", "and for", "then", "suelo comer", "suelo tomar", "normalmente", "a veces", "tomo", "como", "de"]
        var current: MealType?
        var dishes: [Dish] = []
        for raw in parts {
            var part = raw
            for (type, words) in mealWords {
                for w in words where part.range(of: "\\b\(w)\\b", options: .regularExpression) != nil {
                    current = type
                    part = part.replacingOccurrences(of: "\\b\(w)\\b", with: " ", options: .regularExpression)
                }
            }
            for f in filler {
                part = part.replacingOccurrences(of: "\\b\(f)\\b", with: " ", options: .regularExpression)
            }
            part = part.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            let found = matches(part)
            guard !found.items.isEmpty else { continue }
            let name = String(tidy(part).prefix(Dish.nameLimit))
            guard !name.isEmpty, !dishes.contains(where: { $0.name.lowercased() == name.lowercased() }) else { continue }
            let a = analysis(found.items, found.scores)
            dishes.append(Dish(name: name, meal: current ?? .lunch,
                               calories: a.items.reduce(0) { $0 + $1.calories }, protein: a.items.reduce(0) { $0 + $1.protein },
                               carbs: a.items.reduce(0) { $0 + $1.carbs }, fat: a.items.reduce(0) { $0 + $1.fat },
                               healthScore: a.healthScore))
        }
        return Array(dishes.prefix(25))
    }

    /// "i had pasta for " → "Pasta"
    static func tidy(_ s: String) -> String {
        let junk = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.:;-"))
        let leading = ["and ", "then ", "i had ", "i ate ", "had ", "for ", "y ", "luego ", "he comido ", "comí ", "para ", "a ", "an ", "un ", "una "]
        let trailing = [" for", " and", " then", " para", " y", " de"]
        var t = s.trimmingCharacters(in: junk)
        var changed = true
        while changed {
            changed = false
            for w in leading where t.lowercased().hasPrefix(w) {
                t = String(t.dropFirst(w.count)).trimmingCharacters(in: junk); changed = true
            }
            for w in trailing where t.lowercased().hasSuffix(w) {
                t = String(t.dropLast(w.count)).trimmingCharacters(in: junk); changed = true
            }
        }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    static func estimate(_ text: String) -> FoodAnalysis {
        var (items, scores) = matches(text)
        if items.isEmpty {
            items = [FoodItem(name: text.isEmpty ? "Meal" : text.capitalized, calories: 500, protein: 25, carbs: 55, fat: 18)]
            scores = [6]
        }
        return analysis(items, scores)
    }

    private static func analysis(_ items: [FoodItem], _ scores: [Int]) -> FoodAnalysis {
        let title = items.count == 1 ? items[0].name : items.prefix(2).map(\.name).joined(separator: " & ")
        let score = scores.reduce(0, +) / max(scores.count, 1)
        return FoodAnalysis(title: title, items: items, healthScore: score)
    }

    private static func matches(_ text: String) -> (items: [FoodItem], scores: [Int]) {
        let lower = text.lowercased()
        let separators = [" and ", ",", " with ", " plus ", "+", " y ", " con ", ".", "\n"]
        var chunks = [lower]
        for sep in separators { chunks = chunks.flatMap { $0.components(separatedBy: sep) } }
        chunks = chunks.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        var items: [FoodItem] = []
        var scores: [Int] = []
        for chunk in chunks {
            let matches = foods.flatMap { food in food.keys.map { (food, $0) } }
                .filter { chunk.range(of: "\\b\($0.1)\\b", options: .regularExpression) != nil }
                .sorted { $0.1.count > $1.1.count }
            guard let (food, _) = matches.first else { continue }
            let qty = quantity(in: chunk)
            let mult = qty * (chunk.contains("big") || chunk.contains("large") || chunk.contains("grande") ? 1.4 : 1)
            items.append(FoodItem(
                name: qty == 1 ? food.name : "\(food.name) × \(qty.formatted())",
                calories: Int(Double(food.kcal) * mult), protein: Int(Double(food.p) * mult),
                carbs: Int(Double(food.c) * mult), fat: Int(Double(food.f) * mult)))
            scores.append(food.score)
        }
        return (items, scores)
    }

    private static func quantity(in chunk: String) -> Double {
        let words = chunk.split(separator: " ").map(String.init)
        for w in words {
            if let n = Double(w), n > 0, n < 20 { return n }
            if let n = numberWords[w] { return n }
        }
        return 1
    }
}
