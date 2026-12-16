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
    /// Day the user said they ate it ("yesterday", "el lunes"); nil means the day being logged.
    var day: Date? = nil
}

/// How this device unlocks AI features: the subscription's signed StoreKit 2 transaction (Vita's server verifies it
/// and calls OpenAI), or the user's own OpenAI key (kept in the Keychain; the iPhone calls OpenAI directly with it,
/// so it never reaches Vita's server).
struct AIAccess {
    var transaction: String?
    var ownKey: String?
    var unlocked: Bool { ownKey != nil || transaction != nil }
    /// The key to call OpenAI with straight away. The subscription goes first, so a subscriber's key is only used
    /// when the server doesn't accept the subscription.
    var directKey: String? { transaction == nil ? ownKey : nil }
}

/// A problem with your own OpenAI key, worded for the user.
enum OwnKeyProblem: Equatable {
    case invalid, noCredit

    var message: String {
        switch self {
        case .invalid: "OpenAI didn't accept your API key. Check it in You → AI features."
        case .noCredit: "Your OpenAI account is out of credit. Add some at platform.openai.com, or subscribe in You → AI features."
        }
    }
}

struct FoodResult {
    enum Source { case vita, offline }
    /// One entry per meal described (e.g. lunch and dinner in one go).
    var meals: [FoodAnalysis]
    var source: Source
    /// AI estimates need AI features (no active subscription, or the server didn't accept it); `meals` is the offline estimate.
    var needsPro = false
    /// Your own OpenAI key didn't work; `meals` is the offline estimate.
    var keyProblem: OwnKeyProblem?
}

/// Result of a voice log: there's no text to fall back on, so failures are reported instead of estimated.
enum VoiceFoodResult {
    case meals([FoodAnalysis])
    case noFood
    case needsPro
    case dailyLimit
    case unavailable
    case keyProblem(OwnKeyProblem)
}

/// What Home's "Next up" asks the AI for: one dish for the next meal. Sent as JSON, in the same shape to Vita's server
/// and (with your own key) to OpenAI.
struct NextUpRequest: Encodable {
    struct Eaten: Encodable { var title: String; var kcal: Int }
    struct DishInfo: Encodable { var name: String; var meals: [String]; var kcal: Int; var protein: Int }
    var meal: String
    var kcal: Int
    var protein: Int
    var eaten: [Eaten]
    var dishes: [DishInfo]
    /// Foods you don't eat, comma-separated; left out when there are none.
    var avoid: String?
    /// Ideas already shown, for "Another idea".
    var exclude: [String]

    static let maxDishes = 20
    static let maxExclude = 5
    static let avoidLimit = 300
}

/// The AI's idea for the next meal.
struct MealIdea: Codable, Equatable {
    var name: String
    var kcal: Int
    var protein: Int
    /// One short sentence on why it fits now.
    var reason: String
    var fromMyDishes: Bool

    /// The same clean-up as the server's: trimmed and clamped, nil when empty or already shown. It's one of your
    /// dishes only when the name is one of theirs.
    static func cleaned(name: String, kcal: Double, protein: Double, reason: String, request: NextUpRequest) -> MealIdea? {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !name.isEmpty, !request.exclude.contains(where: { $0.lowercased() == name.lowercased() }) else { return nil }
        let mine = request.dishes.contains { $0.name.lowercased() == name.lowercased() }
        return MealIdea(name: name, kcal: min(max(Int(kcal.rounded()), 0), 3000), protein: min(max(Int(protein.rounded()), 0), 300),
                        reason: String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90)),
                        fromMyDishes: mine)
    }
}

enum MealIdeaResult {
    case ok(MealIdea)
    case needsPro
    case keyProblem(OwnKeyProblem)
    case unavailable
}

enum FoodAnalyzer {
    /// With AI features (subscription or own key) meals go to the hosted AI; otherwise (or when it's unreachable)
    /// the on-device estimator.
    /// Estimates one saved dish with the hosted AI: free for everyone (daily cap), AI features not needed.
    static func estimateDish(_ name: String, access: AIAccess) async -> FoodAnalysis {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // A broken own key shouldn't stop the free dish estimate: retry as a free user.
        var result = await ask(trimmed, access: access, dish: true)
        switch result {
        case .invalidKey?, .keyQuota?:
            result = await VitaAPI.analyze(trimmed, transaction: access.transaction, dish: true)
        default: break
        }
        if case .ok(let meals)? = result, let first = meals.first {
            return first
        }
        return LocalFoodEstimator.estimate(trimmed)
    }

    static func analyze(_ text: String, access: AIAccess) async -> FoodResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let offline = LocalFoodEstimator.estimateMeals(trimmed)
        guard access.unlocked else { return FoodResult(meals: offline, source: .offline, needsPro: true) }
        switch await ask(trimmed, access: access) {
        case .ok(let meals)? where !meals.isEmpty:
            return FoodResult(meals: meals, source: .vita)
        case .limitReached(let pro)?:
            return FoodResult(meals: offline, source: .offline, needsPro: !pro)
        case .invalidKey?:
            return FoodResult(meals: offline, source: .offline, keyProblem: .invalid)
        case .keyQuota?:
            return FoodResult(meals: offline, source: .offline, keyProblem: .noCredit)
        default:
            return FoodResult(meals: offline, source: .offline)
        }
    }

    static func analyze(audio: Data, access: AIAccess) async -> VoiceFoodResult {
        guard access.unlocked else { return .needsPro }
        let answer = await withKeyFallback(access) { key in
            await OpenAIDirect.analyze(audio: audio, key: key)
        } server: {
            await VitaAPI.analyze(audio: audio, transaction: access.transaction)
        }
        switch answer {
        case .ok(let meals)? where !meals.isEmpty: return .meals(meals)
        case .ok?, .noFood?: return .noFood
        case .limitReached(let pro)?: return pro ? .dailyLimit : .needsPro
        case .invalidKey?: return .keyProblem(.invalid)
        case .keyQuota?: return .keyProblem(.noCredit)
        case nil: return .unavailable
        }
    }

    /// An idea for the next meal: your own key straight to OpenAI, otherwise Vita's server (subscribers).
    static func nextUp(_ request: NextUpRequest, access: AIAccess) async -> MealIdeaResult {
        guard access.unlocked else { return .needsPro }
        if let key = access.directKey { return await OpenAIDirect.nextUp(request, key: key) }
        let result = await VitaAPI.nextUp(request, transaction: access.transaction)
        if case .needsPro = result, let key = access.ownKey { return await OpenAIDirect.nextUp(request, key: key) }
        return result
    }

    /// Your own key: straight to OpenAI. Otherwise Vita's server.
    private static func ask(_ text: String, access: AIAccess, dish: Bool = false) async -> VitaAPI.Analysis? {
        await withKeyFallback(access) { key in
            await OpenAIDirect.analyze(text, key: key, dish: dish)
        } server: {
            await VitaAPI.analyze(text, transaction: access.transaction, dish: dish)
        }
    }

    /// Your own key when there's no subscription. With one, Vita's server, and your key if the server doesn't accept
    /// the subscription (a test purchase, or one it can't verify). The daily cap doesn't fall back to the key.
    private static func withKeyFallback(_ access: AIAccess, direct: (String) async -> VitaAPI.Analysis?,
                                        server: () async -> VitaAPI.Analysis?) async -> VitaAPI.Analysis? {
        if let key = access.directKey { return await direct(key) }
        let answer = await server()
        if case .limitReached(pro: false)? = answer, let key = access.ownKey { return await direct(key) }
        return answer
    }

    /// "2026-12-14" in the user's calendar and time zone.
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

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
        var date: String?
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
            dish: p.dish ?? "",
            day: p.date.flatMap { dayFormatter.date(from: $0) }.flatMap { $0 <= .now ? $0 : nil }
        )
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
        (.snack, ["snack", "merienda", "merendé", "merende"]),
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
