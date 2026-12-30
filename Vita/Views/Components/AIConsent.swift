import SwiftUI

extension View {
    /// Asks before anything is sent to a third-party AI: food descriptions (voice recordings or text) and, for the
    /// coach, a summary of your health data. `then` runs after either answer; without permission food estimates come
    /// from the built-in food list. Shown once on its own (`state.shouldAskAI`); after that only when the user taps
    /// Turn on (AIOffNote), or opens the coach without having allowed health data (`state.aiHealthConsent`).
    func aiConsentAlert(isPresented: Binding<Bool>, state: AppState, then: @escaping () -> Void) -> some View {
        alert("Use AI features?", isPresented: isPresented) {
            Button("Allow") { state.aiConsentAsked = true; state.aiConsent = true; state.aiHealthConsent = true; then() }
            Button("Don't allow", role: .cancel) { state.aiConsentAsked = true; then() }
        } message: {
            Text("Vita sends to OpenAI, a third-party AI service: what you say or type about your food, to estimate calories and macros; and, when you ask the coach, your question with a summary of your health data (age, sex, height, weight, goals, sleep, heart readings, stress, steps, workouts and meals, from the band, Apple Health and what you log). It goes through Vita's server, or directly if you use your own OpenAI key. Recordings aren't kept. Your name is never sent. You can change this in You.")
        }
    }
}

/// "AI estimates are off · Turn on": shown where AI would be used after the user said "Don't allow", instead of asking
/// again. Turn on shows the permission question (the user asked for it), then runs `onAllowed` if they allow.
struct AIOffNote: View {
    @Environment(AppState.self) private var state
    var onAllowed: () -> Void = {}
    @State private var ask = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
            Text("AI estimates are off")
            Text("·")
            Button("Turn on") { ask = true }
                .fontWeight(.semibold)
                .foregroundStyle(Palette.ink)
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(Palette.secondary)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(Palette.card))
        .aiConsentAlert(isPresented: $ask, state: state) { if state.aiConsent { onAllowed() } }
    }
}
