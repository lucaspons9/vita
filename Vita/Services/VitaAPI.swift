import Foundation

/// Client for Vita's hosted food AI (Supabase edge function `analyze-meal`).
enum VitaAPI {
    enum Analysis {
        case ok([FoodAnalysis], freeRemaining: Int?, pro: Bool)
        case limitReached(pro: Bool)
    }

    enum DishesAnalysis {
        case ok([Dish], freeRemaining: Int?, pro: Bool)
        case limitReached(pro: Bool)
    }

    struct Status { var pro: Bool; var freeRemaining: Int }

    static var endpoint: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "VITA_API_URL") as? String, s.hasPrefix("http") else { return nil }
        return URL(string: s)
    }

    private struct Response: Decodable {
        var analysis: FoodAnalyzer.Payload?
        var meals: [FoodAnalyzer.Payload]?
        var dishes: [FoodAnalyzer.DishPayload]?
        var pro: Bool?
        var free_remaining: Int?
        var error: String?
    }

    /// nil when the service isn't configured or unreachable.
    static func analyze(_ text: String, transaction: String?) async -> Analysis? {
        guard let (code, r) = await post(["device_id": Keychain.deviceID, "text": text, "transaction": transaction]) else { return nil }
        if code == 402 { return .limitReached(pro: r.pro ?? false) }
        guard code == 200, let payloads = r.meals ?? r.analysis.map({ [$0] }) else { return nil }
        let meals = payloads.map(FoodAnalyzer.make).filter { !$0.items.isEmpty }
        return .ok(meals, freeRemaining: r.free_remaining, pro: r.pro ?? false)
    }

    /// A list of usual dishes, split and estimated in one request (one log). nil when unavailable,
    /// including a server that predates the `dishes` action.
    static func analyzeDishes(_ text: String, transaction: String?) async -> DishesAnalysis? {
        guard let (code, r) = await post(["action": "dishes", "device_id": Keychain.deviceID, "text": text, "transaction": transaction]) else { return nil }
        if code == 402 { return .limitReached(pro: r.pro ?? false) }
        guard code == 200, let payloads = r.dishes else { return nil }
        return .ok(payloads.compactMap(FoodAnalyzer.makeDish), freeRemaining: r.free_remaining, pro: r.pro ?? false)
    }

    static func status(transaction: String?) async -> Status? {
        guard let (code, r) = await post(["action": "status", "device_id": Keychain.deviceID, "transaction": transaction]),
              code == 200 else { return nil }
        return Status(pro: r.pro ?? false, freeRemaining: r.free_remaining ?? 0)
    }

    private static func post(_ body: [String: String?]) async -> (Int, Response)? {
        guard let endpoint else { return nil }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 35
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body.compactMapValues { $0 })
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return (code, decoded)
    }
}
