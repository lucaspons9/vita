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
