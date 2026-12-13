import Foundation

/// Client for Vita's hosted food AI (Supabase edge function `analyze-meal`).
enum VitaAPI {
    enum Analysis {
        case ok([FoodAnalysis])
        /// 402: no verified Vita Pro (`pro` false) or the Pro daily fair-use cap.
        case limitReached(pro: Bool)
    }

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
        guard let (code, r) = await post(["device_id": Keychain.deviceID, "text": text, "transaction": transaction,
                                          "purpose": dish ? "dish" : nil]) else { return nil }
        if code == 402 { return .limitReached(pro: r.pro ?? false) }
        guard code == 200, let payloads = r.meals ?? r.analysis.map({ [$0] }) else { return nil }
        let meals = payloads.map(FoodAnalyzer.make).filter { !$0.items.isEmpty }
        return .ok(meals)
    }

    private static func post(_ body: [String: String?]) async -> (Int, Response)? {
        guard let endpoint else { return nil }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body.compactMapValues { $0 })
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode,
              let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return (code, decoded)
    }
}
