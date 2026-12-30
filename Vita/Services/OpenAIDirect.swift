import Foundation

/// AI features with your own OpenAI API key: the iPhone calls OpenAI directly, so the key only ever goes from this
/// iPhone's Keychain to OpenAI, never through Vita's server. Same models, instructions and meal format as the hosted
/// function (`supabase/functions/analyze-meal/index.ts`): keep the two in step.
enum OpenAIDirect {
    static let baseURL = URL(string: "https://api.openai.com/v1")!
    static let model = "gpt-4o-mini"
    /// For takeaways. Keep in step with the server's.
    static let deepModel = "gpt-4o"
    static let transcribeModel = "gpt-4o-mini-transcribe"
    /// How far back a spoken date ("el lunes", "three days ago") may go.
    static let maxDaysBack = 14

    /// Whether OpenAI accepts the key: a free, authenticated call.
    static func checkKey(_ key: String) async -> VitaAPI.KeyCheck {
        var req = URLRequest(url: baseURL.appending(path: "models/\(model)"))
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15
        guard let (_, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode else { return .unreachable }
        switch code {
        case 200: return .ok
        case 401, 403: return .invalid
        default: return .unreachable
        }
    }

    /// Meals in `text`. `dish`: one saved dish, so only the first meal. nil when OpenAI is unreachable.
    static func analyze(_ text: String, key: String, dish: Bool = false) async -> VitaAPI.Analysis? {
        do {
            let meals = try await meals(in: text, key: key)
            return meals.isEmpty ? .noFood : .ok(dish ? Array(meals.prefix(1)) : meals)
        } catch let e as Failure {
            return e.analysis
        } catch {
            return nil
        }
    }

    /// A voice recording (m4a): transcribed, then split into meals. The audio goes to OpenAI only.
    static func analyze(audio: Data, key: String) async -> VitaAPI.Analysis? {
        do {
            let said = try await transcribe(audio, key: key)
            guard !said.isEmpty else { return .noFood }
            let meals = try await meals(in: said, key: key)
            return meals.isEmpty ? .noFood : .ok(meals)
        } catch let e as Failure {
            return e.analysis
        } catch {
            return nil
        }
    }

    /// An idea for Home's "Next up": one dish for the next meal. Same instructions and clean-up as the server's.
    static func nextUp(_ request: NextUpRequest, key: String) async -> MealIdeaResult {
        do {
            var req = URLRequest(url: baseURL.appending(path: "chat/completions"))
            req.httpMethod = "POST"
            req.timeoutInterval = 20
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let input = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
            let body: [String: Any] = [
                "model": model,
                "response_format": ["type": "json_schema", "json_schema": nextUpSchema],
                "temperature": 0.8,
                "max_tokens": 300,
                "messages": [
                    ["role": "system", "content": nextUpPrompt],
                    ["role": "user", "content": input],
                ],
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            struct Completion: Decodable {
                struct Choice: Decodable { struct Message: Decodable { var content: String? }; var message: Message }
                var choices: [Choice]
            }
            struct Idea: Decodable { var name: String; var kcal: Double; var protein: Double; var reason: String }
            let completion = try JSONDecoder().decode(Completion.self, from: try await send(req))
            guard let content = completion.choices.first?.message.content?.data(using: .utf8) else { return .unavailable }
            let idea = try JSONDecoder().decode(Idea.self, from: content)
            guard let cleaned = MealIdea.cleaned(name: idea.name, kcal: idea.kcal, protein: idea.protein,
                                                 reason: idea.reason, request: request) else { return .unavailable }
            return .ok(cleaned)
        } catch Failure.invalidKey {
            return .keyProblem(.invalid)
        } catch Failure.noCredit {
            return .keyProblem(.noCredit)
        } catch {
            return .unavailable
        }
    }

    /// A question to the coach, with your data summary and the conversation so far. Same instructions as the server's.
    static func chat(context: String, turns: [CoachService.Turn], audio: Data?, key: String,
                     deep: Bool = false) async -> CoachService.Answer {
        do {
            var turns = turns
            var heard: String?
            if let audio {
                let said = try await transcribe(audio, key: key, hint: chatHint)
                guard !said.isEmpty else { return .noSpeech }
                heard = said
                turns.append(.init(role: "user", content: String(said.prefix(CoachService.maxChars))))
            }
            var req = URLRequest(url: baseURL.appending(path: "chat/completions"))
            req.httpMethod = "POST"
            req.timeoutInterval = 40
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let system = ["role": "system", "content": chatPrompt + "\n\nTheir data:\n" + context]
            let body: [String: Any] = [
                "model": deep ? deepModel : model,
                "temperature": 0.4,
                "max_tokens": 400,
                "messages": [system] + turns.map { ["role": $0.role, "content": $0.content] },
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            struct Completion: Decodable {
                struct Choice: Decodable { struct Message: Decodable { var content: String? }; var message: Message }
                var choices: [Choice]
            }
            let completion = try JSONDecoder().decode(Completion.self, from: try await send(req))
            let reply = (completion.choices.first?.message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return reply.isEmpty ? .unreachable : .ok(reply: reply, heard: heard)
        } catch Failure.invalidKey {
            return .keyProblem(.invalid)
        } catch Failure.noCredit {
            return .keyProblem(.noCredit)
        } catch {
            return .unreachable
        }
    }

    // MARK: OpenAI calls

    private enum Failure: Error {
        case invalidKey, noCredit, other

        var analysis: VitaAPI.Analysis? {
            switch self {
            case .invalidKey: .invalidKey
            case .noCredit: .keyQuota
            case .other: nil
            }
        }
    }

    /// Throws `invalidKey` for 401/403 and `noCredit` for 429 insufficient_quota.
    private static func send(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 200 { return data }
        if code == 401 || code == 403 { throw Failure.invalidKey }
        if code == 429, let body = try? JSONDecoder().decode(ErrorBody.self, from: data),
           body.error?.code == "insufficient_quota" { throw Failure.noCredit }
        throw Failure.other
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { var code: String? }
        var error: Detail?
    }

    private static func meals(in text: String, key: String) async throws -> [FoodAnalysis] {
        let today = FoodAnalyzer.dayFormatter.string(from: .now)
        var req = URLRequest(url: baseURL.appending(path: "chat/completions"))
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "response_format": ["type": "json_schema", "json_schema": mealsSchema],
            "temperature": 0.2,
            "max_tokens": 2000,
            "messages": [
                ["role": "system", "content": systemPrompt(today: today)],
                ["role": "user", "content": text],
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        struct Completion: Decodable {
            struct Choice: Decodable { struct Message: Decodable { var content: String? }; var message: Message }
            var choices: [Choice]
        }
        struct Meals: Decodable { var meals: [FoodAnalyzer.Payload] }
        let completion = try JSONDecoder().decode(Completion.self, from: try await send(req))
        guard let content = completion.choices.first?.message.content?.data(using: .utf8) else { throw Failure.other }
        let parsed = try JSONDecoder().decode(Meals.self, from: content)

        // Same clean-up as the server: at most 8 meals, never in the future, never further back than two weeks.
        let oldest = Calendar.current.date(byAdding: .day, value: -maxDaysBack, to: Calendar.current.startOfDay(for: .now))!
        return parsed.meals.prefix(8).compactMap { p -> FoodAnalysis? in
            var p = p
            if let day = p.date.flatMap(FoodAnalyzer.dayFormatter.date(from:)), day < oldest { p.date = nil }
            let meal = FoodAnalyzer.make(p)
            return meal.items.isEmpty ? nil : meal
        }
    }

    private static let mealsHint = "Someone lists what they ate, in Spanish or English: dishes, quantities, desayuno, comida, cena, "
        + "merienda, breakfast, lunch, dinner, ayer, yesterday."
    private static let chatHint = "Someone asks a health coach about their sleep, activity, food or heart rate, in Spanish or English."

    private static func transcribe(_ audio: Data, key: String, hint: String? = nil) async throws -> String {
        let boundary = "vita-\(UUID().uuidString)"
        var req = URLRequest(url: baseURL.appending(path: "audio/transcriptions"))
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("model", transcribeModel)
        field("response_format", "json")
        field("prompt", hint ?? mealsHint)
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"meal.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(audio)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        struct Transcript: Decodable { var text: String? }
        let t = try JSONDecoder().decode(Transcript.self, from: try await send(req))
        return (t.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Instructions (same as the server's)

    private static func systemPrompt(today: String) -> String {
        let weekday: String = {
            guard let d = FoodAnalyzer.dayFormatter.date(from: today) else { return "" }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEEE"
            return f.string(from: d)
        }()
        return """
        You are a nutrition assistant for a calorie and macro tracker. The user describes what they ate, in Spanish or
        English (sometimes mixed), often several meals at once and sometimes on previous days. The text may be a voice
        transcript, so ignore filler words and self-corrections (keep the corrected version).
        Today is \(weekday) \(today).
        Split it into one entry per meal eaten (e.g. breakfast and lunch yesterday, dinner today = 3 entries).
        For each meal:
        - type: "breakfast", "lunch", "dinner" or "snack". Spanish: desayuno = breakfast, comida/almuerzo = lunch,
          cena = dinner, merienda/picoteo = snack. If not said, infer it from the food and context, else null.
        - date: the day it was eaten as YYYY-MM-DD, resolved against today (ayer = yesterday, anteayer = 2 days ago,
          "el lunes" = the most recent Monday). null if the user didn't say a day (it then means the day being logged).
        - dish: what they said they ate for that meal, in their words and language, tidied up.
        - title: a short meal name in the user's language.
        - standard: the same meal as a fixed list of its main components, ALWAYS in English, lowercase, singular, plain
          food names with no cooking methods, brands, sizes or adjectives, most important first, comma-separated
          (e.g. "chicken, rice, salad"). The same food must always get exactly the same standard, whatever the wording.
        - items: each food with a realistic portion (use any quantity they gave; otherwise a typical adult portion,
          Spanish portions for Spanish dishes). calories in kcal; protein, carbs, fat in grams. Count cooking oil
          and sauces where the dish usually has them, and drinks with calories (beer, wine, juice, milk in coffee).
        - health_score: integer 1-10.
        If there is no food at all, return an empty meals list.
        """
    }

    private static let chatPrompt = """
    You are the coach in Vita, a health app. You get a summary of the user's own data and their questions.
    - Answer from that data. When it isn't enough to say, say so. Never invent numbers.
    - Be short and plain: at most about 100 words, no headings or markdown. Add one concrete next step when useful.
    - You are not a doctor: no diagnosis or treatment. For symptoms or worrying readings, tell them to see a doctor.
    - Calories burned and the scores are estimates. Recovery already includes sleep, so don't present their link as a finding.
    - Never suggest foods they don't eat, or extreme diets, fasting or training through pain.
    - Reply in the language of the question.
    """

    private static let nextUpPrompt = """
    You suggest what to eat next in a calorie and macro tracker. You get JSON: meal (breakfast, lunch, dinner or
    snack), kcal and protein (grams) to aim for at that meal, eaten (what the user ate today), dishes (their usual
    dishes: name, meals, kcal, protein), avoid (foods they don't eat, in their words; may be empty) and exclude
    (ideas already shown).
    Suggest ONE dish for that meal:
    - Close to the kcal target, with at least the protein target when you can.
    - Either one of their dishes that suits the meal (use its exact name, kcal and protein), or a new dish close to
      their taste: similar cuisine and ingredients. Vary from what they already ate today.
    - Never anything that goes against avoid (diets, allergies, intolerances, foods they dislike). Never a name in exclude.
    - name: short (max 40 characters), sentence case, in the language of their dish names (English if there are none).
    - kcal and protein (grams) for the portion you suggest.
    - reason: one short sentence (max 70 characters) in the same language, on why it fits now.
    - from_my_dishes: true only when it is one of their dishes.
    """

    private static let nextUpSchema: [String: Any] = [
        "name": "nextup", "strict": true,
        "schema": [
            "type": "object", "additionalProperties": false,
            "required": ["name", "kcal", "protein", "reason", "from_my_dishes"],
            "properties": [
                "name": ["type": "string"], "kcal": ["type": "number"], "protein": ["type": "number"],
                "reason": ["type": "string"], "from_my_dishes": ["type": "boolean"],
            ] as [String: Any],
        ] as [String: Any],
    ]

    private static let mealsSchema: [String: Any] = {
        func nullable(_ t: String) -> [String: Any] { ["type": [t, "null"]] }
        let number: [String: Any] = ["type": "number"]
        let item: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["name", "calories", "protein", "carbs", "fat"],
            "properties": ["name": ["type": "string"], "calories": number, "protein": number, "carbs": number, "fat": number],
        ]
        let meal: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["type", "date", "dish", "title", "standard", "health_score", "items"],
            "properties": [
                "type": ["type": ["string", "null"], "enum": ["breakfast", "lunch", "dinner", "snack", NSNull()]] as [String: Any],
                "date": nullable("string"),
                "dish": ["type": "string"],
                "title": ["type": "string"],
                "standard": ["type": "string"],
                "health_score": ["type": "integer"],
                "items": ["type": "array", "items": item] as [String: Any],
            ] as [String: Any],
        ]
        return [
            "name": "meals", "strict": true,
            "schema": [
                "type": "object", "additionalProperties": false, "required": ["meals"],
                "properties": ["meals": ["type": "array", "items": meal] as [String: Any]],
            ] as [String: Any],
        ]
    }()
}
