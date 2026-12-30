import Foundation

/// One question to the coach: your own OpenAI key straight to OpenAI (`OpenAIDirect.chat`), otherwise Vita's server
/// (subscribers, `"purpose": "chat"` in `supabase/functions/analyze-meal`).
enum CoachService {
    /// Keep in step with the server's limits.
    static let maxTurns = 10
    static let maxChars = 1000
    static let maxContextChars = 8000

    struct Turn: Encodable {
        /// "user" or "assistant".
        var role: String
        var content: String
    }

    enum Answer {
        /// `heard`: what was said, for a voice question.
        case ok(reply: String, heard: String?)
        /// Nothing could be made out in the recording.
        case noSpeech
        case notSubscribed
        case dailyLimit
        /// The server doesn't answer questions yet (not deployed).
        case notAvailable
        case unreachable
        case keyProblem(OwnKeyProblem)
    }

    /// With `audio`, the recording is the question and `turns` is what came before it. `deep`: the bigger model,
    /// for takeaways.
    static func ask(context: String, turns: [Turn], audio: Data?, access: AIAccess, deep: Bool = false) async -> Answer {
        if let key = access.directKey {
            return await OpenAIDirect.chat(context: context, turns: turns, audio: audio, key: key, deep: deep)
        }
        let answer = await server(context: context, turns: turns, audio: audio, transaction: access.transaction, deep: deep)
        // Your own key when the server can't take the subscription. The daily cap doesn't fall back to it.
        switch answer {
        case .notSubscribed, .notAvailable:
            if let key = access.ownKey {
                return await OpenAIDirect.chat(context: context, turns: turns, audio: audio, key: key, deep: deep)
            }
        default: break
        }
        return answer
    }

    private struct Body: Encodable {
        /// Everything is nested so that a server without the chat finds no meal text or audio to act on.
        struct Chat: Encodable {
            var context: String
            var messages: [Turn]
            var audio: String?
            var deep: Bool
        }
        var purpose = "chat"
        var device_id: String
        var transaction: String?
        var today: String
        var chat: Chat
    }

    private struct Response: Decodable {
        var reply: String?
        var transcript: String?
        var error: String?
    }

    private static func server(context: String, turns: [Turn], audio: Data?, transaction: String?,
                               deep: Bool) async -> Answer {
        guard let endpoint = VitaAPI.endpoint else { return .notAvailable }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = audio == nil ? 45 : 90
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = Body(device_id: Keychain.deviceID, transaction: transaction,
                        today: FoodAnalyzer.dayFormatter.string(from: .now),
                        chat: .init(context: context, messages: turns, audio: audio?.base64EncodedString(), deep: deep))
        req.httpBody = try? JSONEncoder().encode(body)
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode else { return .unreachable }
        let r = try? JSONDecoder().decode(Response.self, from: data)
        switch code {
        case 200:
            // An older function could answer something else entirely.
            guard let reply = r?.reply, !reply.isEmpty else { return .notAvailable }
            return .ok(reply: reply, heard: r?.transcript)
        // The function as deployed before the chat answers `bad_text`.
        case 400, 404: return .notAvailable
        case 402: return r?.error == "daily_limit" ? .dailyLimit : .notSubscribed
        case 422: return .noSpeech
        default: return .unreachable
        }
    }
}
