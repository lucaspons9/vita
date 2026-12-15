import SwiftUI

extension View {
    /// Asks before food descriptions (voice recordings or text) are sent to a third-party AI. `then` runs after either answer;
    /// without permission the estimate comes from the built-in food list.
    func aiConsentAlert(isPresented: Binding<Bool>, state: AppState, then: @escaping () -> Void) -> some View {
        alert("Use AI estimates?", isPresented: isPresented) {
            Button("Allow") { state.aiConsent = true; then() }
            Button("Don't allow", role: .cancel) { then() }
        } message: {
            Text("Vita will send what you say or type about your food (the voice recording or the text) to OpenAI, a third-party AI service, to estimate calories and macros (through Vita's server, or directly if you use your own OpenAI key). Recordings aren't kept. Your name and Apple Health data are not sent. You can change this in You.")
        }
    }
}
