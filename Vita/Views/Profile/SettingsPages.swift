import StoreKit
import SwiftUI

/// You → Appearance.
struct AppearanceView: View {
    @AppStorage(Appearance.key, store: AppGroup.defaults) private var appearance = Appearance.system

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("System follows your iPhone's Light or Dark setting. Widgets follow this too.")
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// You → AI and subscription.
struct AISettingsView: View {
    @Environment(AppState.self) private var state
    @State private var showPaywall = false

    var body: some View {
        Form {
            Section {
                if state.pro.isPro {
                    LabeledContent("Subscription", value: "Active")
                    Button("Manage subscription") { Task { await showManageSubscriptions() } }
                } else {
                    Button("Subscribe") { showPaywall = true }
                }
                NavigationLink { OwnKeyView() } label: {
                    LabeledContent("Your own OpenAI key", value: state.ownOpenAIKey.map(OwnKeyView.masked) ?? "Not set")
                }
                if !state.pro.isPro {
                    Button("Restore purchases") { Task { await state.pro.restore() } }
                }
                if let problem = state.ownKeyProblem, !state.pro.isPro {
                    Text(problem.message).font(.system(size: 13)).foregroundStyle(Palette.protein)
                } else if let error = state.pro.lastError, !state.aiUnlocked {
                    Text(error).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
            } header: {
                Text("AI features")
            } footer: {
                Text(footer)
            }
        }
        .navigationTitle("AI and subscription")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPaywall) { PaywallSheet() }
        .task { await state.pro.load() }
    }

    private var footer: String {
        if state.pro.isPro { return "Log meals by voice, with AI calories and macros." }
        if state.ownOpenAIKey != nil { return "Log meals by voice, with AI calories and macros, using your OpenAI account." }
        return "Log meals by voice, with AI calories and macros: subscribe, or use your own OpenAI key and pay OpenAI directly. Without them, typed meals use a built-in food list."
    }

    /// Apple's sheet to change or cancel the subscription.
    private func showManageSubscriptions() async {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
        else { return }
        try? await AppStore.showManageSubscriptions(in: scene)
        await state.pro.refresh()
    }
}

/// You → Data and privacy.
struct DataPrivacyView: View {
    @Environment(AppState.self) private var state
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                if state.healthConnected {
                    LabeledContent("Apple Health", value: "Connected")
                } else {
                    Button("Connect Apple Health") { Task { await state.connectHealth() } }
                }
                Toggle("AI estimates (OpenAI)", isOn: Binding(
                    get: { state.aiConsent }, set: { state.aiConsentAsked = true; state.aiConsent = $0 }))
#if DEBUG
                NavigationLink("Band test") { BandTestView() }
#endif
                Link("Privacy policy", destination: Links.privacy)
                Link("Terms of use", destination: Links.terms)
                Button("Start over", role: .destructive) { confirmReset = true }
            } footer: {
                Text("Vita reads your steps and walking distance from Apple Health. AI estimates sends your food descriptions to OpenAI. The coach, if you allow it, also sends a summary of your health data. Start over erases everything on this iPhone, your OpenAI key included.")
            }
        }
        .navigationTitle("Data and privacy")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.warning, trigger: confirmReset) { _, showing in showing }
        .confirmationDialog("Erase your data and redo onboarding?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { state.resetAll() }
        }
    }
}
