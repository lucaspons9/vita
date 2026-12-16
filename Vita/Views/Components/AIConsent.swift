import SwiftUI

extension View {
    /// Asks before food descriptions (voice recordings or text) are sent to a third-party AI. `then` runs after either answer;
    /// without permission the estimate comes from the built-in food list. Shown once on its own (`state.shouldAskAI`);
    /// after that only when the user taps Turn on (AIOffNote).
    func aiConsentAlert(isPresented: Binding<Bool>, state: AppState, then: @escaping () -> Void) -> some View {
        alert("Use AI estimates?", isPresented: isPresented) {
            Button("Allow") { state.aiConsentAsked = true; state.aiConsent = true; then() }
            Button("Don't allow", role: .cancel) { state.aiConsentAsked = true; then() }
        } message: {
            Text("Vita will send what you say or type about your food (the voice recording or the text) to OpenAI, a third-party AI service, to estimate calories and macros (through Vita's server, or directly if you use your own OpenAI key). Recordings aren't kept. Your name and Apple Health data are not sent. You can change this in You.")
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
