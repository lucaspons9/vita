import SwiftUI

extension View {
    /// Asks before food descriptions are sent to a third-party AI. `then` runs after either answer;
    /// without permission the estimate comes from the built-in food list.
    func aiConsentAlert(isPresented: Binding<Bool>, state: AppState, then: @escaping () -> Void) -> some View {
        alert("Use AI estimates?", isPresented: isPresented) {
            Button("Allow") { state.aiConsent = true; then() }
            Button("Don't allow", role: .cancel) { then() }
        } message: {
            Text("Vita will send the text describing your food to its server and to OpenAI, a third-party AI service, to estimate calories and macros. Your name and Apple Health data are not sent. You can change this in You.")
        }
    }
}
