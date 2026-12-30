import Foundation
import Observation

/// The one to three takeaways on top of Stats, written by a bigger model only when you tap for them, and kept until
/// you ask again. The app hands over what it worked out; the model looks through the days and writes.
@MainActor
@Observable
final class Takeaways {
    static let shared = Takeaways()

    struct Saved: Codable {
        var date: Date
        /// `activitySince` of who they were written for: it changes on "Start over".
        var owner: Date
        var messages: [Insights.Message]
    }

    static let key = "takeaways"

    private(set) var loading = false
    private(set) var error: String?
    private var stored = AppGroup.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }

    func saved(for state: AppState) -> Saved? { stored?.owner == state.activitySince ? stored : nil }

    func generate(for state: AppState) async {
        guard state.aiUnlocked, state.aiConsent, state.aiHealthConsent, !loading else { return }
        error = nil
        let days = StatsData.days(state)
        guard days.contains(where: { $0.sleepHours > 0 || $0.steps > 0 || $0.mealCount > 0 || $0.workoutMinutes > 0 }) else {
            error = "Not enough data yet."
            return
        }
        loading = true
        defer { loading = false }
        let owner = state.activitySince

        let reply: String
        if state.voiceDemo {
            try? await Task.sleep(for: .seconds(1))
            reply = "Sleep is the thing to fix | You reached 8h on 1 of the last 7 nights. Try lights out 30 minutes earlier tonight.\nMovement is holding up | You reached your steps on 6 of 7 days."
        } else {
            let context = Self.findings(days, goals: state.insightGoals) + "\n\n" + CoachSummary.text(for: state)
            let answer = await CoachService.ask(context: String(context.prefix(CoachService.maxContextChars)),
                                                turns: [.init(role: "user", content: Self.question)],
                                                audio: nil, access: state.aiAccess, deep: true)
            switch answer {
            case .ok(let text, _):
                reply = text
            case .dailyLimit:
                error = "That's all the questions for today. Ask again tomorrow."
                return
            case .notSubscribed:
                await state.pro.refresh()
                error = "Vita couldn't confirm your subscription."
                return
            case .notAvailable:
                error = "Not available with the subscription yet. With your own OpenAI key it works now."
                return
            case .keyProblem(let problem):
                state.ownKeyProblem = problem
                error = problem.message
                return
            case .noSpeech, .unreachable:
                error = "Couldn't get takeaways. Check your connection."
                return
            }
        }
        // Started over or withdrew permission while waiting.
        guard owner == state.activitySince, state.aiHealthConsent else { return }
        let messages = Insights.messages(from: reply)
        guard !messages.isEmpty else {
            error = "Couldn't get takeaways. Try again."
            return
        }
        stored = Saved(date: .now, owner: owner, messages: messages)
        AppGroup.defaults.set(try? JSONEncoder().encode(stored), forKey: Self.key)
    }

    static let question = """
    Write my takeaways: 1 to 3, only what is really worth telling me, most important first. Look through my days \
    yourself for what goes together or keeps happening (bedtimes, wake times, workout times, weekends, food), and \
    use "Stands out" too. Claim a link only if at least 3 days show it, say how many, and call it something you \
    noticed, not a cause. For long averages use only the numbers given. Skip anything small or obvious. If nothing \
    matters, write one short takeaway saying things look steady. One per line, exactly as: Title | Text. Title up to \
    6 words. Text up to 2 short plain sentences and, when useful, one thing to do. No other text.
    """

    /// What the app itself found worth a look, so the model doesn't have to do the math.
    static func findings(_ days: [DaySummary], goals: InsightGoals, today: Date = .now) -> String {
        let cal = Calendar.current
        var out: [String] = []
        for p in Insights.patterns(days, goals: goals, today: today).prefix(3) {
            out.append("Pattern, last 90 days: \(p.sentence) (\(p.withDays) days against \(p.withoutDays)).")
        }
        for area in StatsArea.allCases {
            let s = StatsData.series(days, area: area, period: .week, goals: goals, today: today)
            if (s.direction ?? 0) != 0 { out.append("\(s.headline): \(s.detail(.week)).") }
        }
        let body = StatsData.series(days, area: .body, period: .week, goals: goals, today: today)
        let lastThree = body.daily.suffix(3)
        if body.goal > 0, lastThree.count == 3, lastThree.allSatisfy({ $0.value >= body.goal + 3 }) {
            out.append("Resting heart rate above your usual \(body.format(body.goal)) for 3 days.")
        }
        if let last = days.last(where: { $0.workoutMinutes > 0 })?.date,
           let gap = cal.dateComponents([.day], from: cal.startOfDay(for: last), to: cal.startOfDay(for: today)).day, gap >= 4 {
            out.append("No workout logged for \(gap) days.")
        }
        if let focus = Insights.focus(days, goals: goals, today: today), focus.pillar != nil {
            out.append("Furthest from goal: \(focus.detail)")
        }
        return out.isEmpty ? "Stands out: nothing." : "Stands out:\n" + out.joined(separator: "\n")
    }
}
