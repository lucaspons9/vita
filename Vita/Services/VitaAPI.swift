import Foundation

/// Client for Vita's hosted food AI (Supabase edge function `analyze-meal`).
enum VitaAPI {
    enum Analysis {
        case ok([FoodAnalysis])
        /// 402: no AI features (`pro` false) or the subscription's daily fair-use cap.
        case limitReached(pro: Bool)
        /// 422: nothing that sounds like food (empty or unrelated recording).
        case noFood
        /// Your own OpenAI key (OpenAIDirect, never this server): OpenAI rejected it, or it has no credit left.
        case invalidKey
        case keyQuota
    }

    enum KeyCheck { case ok, invalid, unreachable }

    static var endpoint: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "VITA_API_URL") as? String, s.hasPrefix("http") else { return nil }
        return URL(string: s)
    }

    private struct Response: Decodable {
        var analysis: FoodAnalyzer.Payload?
        var meals: [FoodAnalyzer.Payload]?
        var pro: Bool?
        var error: String?
    }

    /// nil when the service isn't configured or unreachable. `dish`: estimate one saved dish (free, daily cap).
    static func analyze(_ text: String, transaction: String?, dish: Bool = false) async -> Analysis? {
        await request(["text": text, "purpose": dish ? "dish" : nil], transaction: transaction)
    }

    /// A voice recording (m4a): the server transcribes it with OpenAI and splits it into meals, each with its
    /// own day when you said one ("yesterday…"). The audio isn't kept. Needs AI features.
    static func analyze(audio: Data, transaction: String?) async -> Analysis? {
        await request(["audio": audio.base64EncodedString()], transaction: transaction, timeout: 60)
    }

    enum TryResult {
        case ok([FoodAnalysis])
        /// Nothing that sounds like food.
        case noFood
        /// This onboarding used all its free recordings, or this iPhone all its free onboardings.
        case limit
        case unavailable
    }

    /// Onboarding, "Try it": a recording → meals, like a voice log but free. A few onboardings per iPhone, a few
    /// recordings in each; `session` is this onboarding run.
    static func tryLogging(audio: Data, session: UUID) async -> TryResult {
        let body: [String: String?] = [
            "purpose": "try", "audio": audio.base64EncodedString(), "device_id": Keychain.deviceID,
            "session_id": session.uuidString.lowercased(), "today": FoodAnalyzer.dayFormatter.string(from: .now),
        ]
        guard let (code, r) = await post(body, timeout: 60) else { return .unavailable }
        switch code {
        case 200:
            let meals = (r.meals ?? []).map(FoodAnalyzer.make).filter { !$0.items.isEmpty }
            return meals.isEmpty ? .noFood : .ok(meals)
        case 422: return .noFood
        case 429: return .limit
        default: return .unavailable
        }
    }

    private static func request(_ fields: [String: String?], transaction: String?, timeout: TimeInterval = 30) async -> Analysis? {
        var body = fields
        body["device_id"] = Keychain.deviceID
        body["transaction"] = transaction
        // Your local date, so "yesterday" / "ayer" means your yesterday.
        body["today"] = FoodAnalyzer.dayFormatter.string(from: .now)
        guard let (code, r) = await post(body, timeout: timeout) else { return nil }
        if code == 402 { return .limitReached(pro: r.pro ?? false) }
        if code == 422 { return .noFood }
        guard code == 200, let payloads = r.meals ?? r.analysis.map({ [$0] }) else { return nil }
        let meals = payloads.map(FoodAnalyzer.make).filter { !$0.items.isEmpty }
        return .ok(meals)
    }

    private struct NextUpBody: Encodable {
        var purpose = "nextup"
        var device_id: String
        var transaction: String?
        var today: String
        var nextup: NextUpRequest
    }

    private struct NextUpResponse: Decodable {
        struct Idea: Decodable {
            var name: String
            var kcal: Double
            var protein: Double
            var reason: String
        }
        var nextup: Idea?
        var pro: Bool?
        var error: String?
    }

    /// An idea for the next meal (subscribers; counts against the daily cap like a meal log).
    static func nextUp(_ request: NextUpRequest, transaction: String?) async -> MealIdeaResult {
        guard let endpoint else { return .unavailable }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = NextUpBody(device_id: Keychain.deviceID, transaction: transaction,
                              today: FoodAnalyzer.dayFormatter.string(from: .now), nextup: request)
        req.httpBody = try? JSONEncoder().encode(body)
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode else { return .unavailable }
        // 402: no AI features, or (`pro` true) the subscription's daily cap.
        if code == 402 { return (try? JSONDecoder().decode(NextUpResponse.self, from: data))?.pro == true ? .unavailable : .needsPro }
        guard code == 200, let idea = (try? JSONDecoder().decode(NextUpResponse.self, from: data))?.nextup,
              let cleaned = MealIdea.cleaned(name: idea.name, kcal: idea.kcal, protein: idea.protein,
                                             reason: idea.reason, request: request) else { return .unavailable }
        return .ok(cleaned)
    }

    enum DishesResult {
        case ok([Dish])
        /// Nothing that sounds like food.
        case noFood
        /// This onboarding used all its recordings, or this iPhone all its free onboardings.
        case recordingLimit
        case onboardingLimit
        case unavailable
    }

    private struct DishPayload: Decodable {
        var name: String
        var meals: [String]
        var calories, protein, carbs, fat: Double
        var health_score: Int?
    }

    private struct DishesResponse: Decodable {
        var dishes: [DishPayload]?
        var error: String?
    }

    /// Onboarding, "What do you usually eat?": a recording → up to 20 dishes for My dishes. Free, a few onboardings
    /// per iPhone; `session` is this onboarding run. The audio goes to OpenAI through Vita's server and isn't kept.
    static func onboardingDishes(audio: Data, session: UUID) async -> DishesResult {
        guard let endpoint else { return .unavailable }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = [
            "purpose": "dishes", "audio": audio.base64EncodedString(),
            "device_id": Keychain.deviceID, "session_id": session.uuidString.lowercased(),
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode else { return .unavailable }
        let r = try? JSONDecoder().decode(DishesResponse.self, from: data)
        switch (code, r?.error) {
        case (200, _):
            let dishes = (r?.dishes ?? []).prefix(20).compactMap(Self.dish)
            return dishes.isEmpty ? .noFood : .ok(dishes)
        case (422, _): return .noFood
        case (429, "onboarding_limit"): return .onboardingLimit
        case (429, _): return .recordingLimit
        default: return .unavailable
        }
    }

    enum AvoidResult {
        case ok([String])
        case noFood
        case dailyLimit
        case unavailable
    }

    private struct AvoidResponse: Decodable { var foods: [String]? }

    /// "Foods you don't eat": a recording → short food names ("Pork", "Lactose"). Free, on the daily dish counter.
    static func avoidFoods(audio: Data, transaction: String?) async -> AvoidResult {
        guard let endpoint else { return .unavailable }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: String] = ["purpose": "avoid", "audio": audio.base64EncodedString(), "device_id": Keychain.deviceID]
        body["transaction"] = transaction
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode else { return .unavailable }
        switch code {
        case 200:
            let foods = (try? JSONDecoder().decode(AvoidResponse.self, from: data))?.foods ?? []
            let clean = foods.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return clean.isEmpty ? .noFood : .ok(Array(clean.prefix(30)))
        case 422: return .noFood
        case 429: return .dailyLimit
        default: return .unavailable
        }
    }

    private static func dish(_ p: DishPayload) -> Dish? {
        let name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let meals = p.meals.compactMap(MealType.init(rawValue:))
        return Dish(name: String(name.prefix(Dish.nameLimit)), meal: meals.first ?? .lunch,
                    alsoMeal: meals.count > 1 ? meals[1] : (meals.isEmpty ? .dinner : nil),
                    calories: Int(p.calories.rounded()), protein: Int(p.protein.rounded()),
                    carbs: Int(p.carbs.rounded()), fat: Int(p.fat.rounded()),
                    healthScore: min(max(p.health_score ?? 7, 1), 10))
    }

    private static func post(_ body: [String: String?], timeout: TimeInterval) async -> (Int, Response)? {
        guard let endpoint else { return nil }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body.compactMapValues { $0 })
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return (code, decoded)
    }
}
