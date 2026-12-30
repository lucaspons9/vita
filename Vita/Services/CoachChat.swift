import Foundation
import Observation

struct ChatMessage: Identifiable, Equatable {
    enum Role: String { case user, assistant }
    var id = UUID()
    var role: Role
    var text: String
}

/// The conversation with the coach. Kept in memory while the app runs, so closing the sheet doesn't lose it.
@MainActor
@Observable
final class CoachChat {
    static let shared = CoachChat()

    private(set) var messages: [ChatMessage] = []
    private(set) var thinking = false
    private(set) var error: String?
    /// `activitySince` of the person talking: it changes on "Start over".
    private var owner: Date?

    func prepare(for state: AppState) {
        guard owner != state.activitySince else { return }
        owner = state.activitySince
        messages = []
        error = nil
    }

    func report(_ message: String?) { error = message }

    /// Puts something the coach already wrote into the conversation, once, to ask about it.
    func show(_ text: String, state: AppState) {
        prepare(for: state)
        error = nil
        if messages.last?.text != text { messages.append(ChatMessage(role: .assistant, text: text)) }
    }

    /// Today's takeaways as the coach's answer, written now if there are none from today or `fresh` ones are wanted.
    func takeaways(for state: AppState, fresh: Bool = false) async {
        prepare(for: state)
        guard !thinking else { return }
        error = nil
        let takeaways = Takeaways.shared
        let today = takeaways.saved(for: state).map { Calendar.current.isDateInToday($0.date) } ?? false
        if fresh || !today {
            thinking = true
            await takeaways.generate(for: state)
            thinking = false
            if let failure = takeaways.error {
                error = failure
                return
            }
        }
        guard let saved = takeaways.saved(for: state) else { return }
        show(saved.messages.map { "\($0.title): \($0.text)" }.joined(separator: "\n\n"), state: state)
    }

    /// Sends a typed or a recorded question. False when it didn't go through, so the text can be put back.
    @discardableResult
    func send(_ text: String?, audio: Data? = nil, state: AppState) async -> Bool {
        prepare(for: state)
        guard !thinking, state.aiUnlocked, state.aiConsent, state.aiHealthConsent else { return false }
        error = nil
        thinking = true
        defer { thinking = false }

        let question = text.map { ChatMessage(role: .user, text: String($0.prefix(CoachService.maxChars))) }
        if let question { messages.append(question) }
        let turns = messages.suffix(CoachService.maxTurns).map {
            CoachService.Turn(role: $0.role.rawValue, content: String($0.text.prefix(CoachService.maxChars)))
        }
        let asked = owner

        let answer: CoachService.Answer
        if state.voiceDemo {
            try? await Task.sleep(for: .seconds(1))
            answer = .ok(reply: "You slept a bit less than your goal this week. Try going to bed 20 minutes earlier tonight.",
                         heard: audio == nil ? nil : "How did I sleep this week?")
        } else {
            answer = await CoachService.ask(context: CoachSummary.text(for: state), turns: turns, audio: audio,
                                            access: state.aiAccess)
        }
        // Started over while waiting.
        guard asked == state.activitySince else { return true }

        switch answer {
        case .ok(let reply, let heard):
            if question == nil { messages.append(ChatMessage(role: .user, text: heard ?? "Voice question")) }
            messages.append(ChatMessage(role: .assistant, text: reply))
            return true
        case .noSpeech:
            error = "I didn't catch that. Try again."
        case .notSubscribed:
            await state.pro.refresh()
            error = "Vita couldn't confirm your subscription. Try again, or check You → AI features."
        case .dailyLimit:
            error = "That's all the questions for today. Ask again tomorrow."
        case .notAvailable:
            error = "The coach isn't available with the subscription yet. It will be after a server update; with your own OpenAI key it works now."
        case .unreachable:
            error = "Couldn't get an answer. Check your connection and try again."
        case .keyProblem(let problem):
            state.ownKeyProblem = problem
            error = problem.message
        }
        if let question { messages.removeAll { $0.id == question.id } }
        return false
    }
}
